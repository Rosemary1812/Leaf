// Windows platform adapter. The GTK thread owns the active enumeration.
// Paths crossing the Blood boundary are UTF-8, with '/' between components.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <wchar.h>

enum { CAP=4097, ENTRIES=4096, DEPTH=12 };
static int wide(const char *s,wchar_t *out) {
    return MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,s,-1,out,CAP);
}
static int utf8(const wchar_t *s,char *out,int cap) {
    return WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,s,-1,out,cap,NULL,NULL);
}
static bool drive(const char *p) {
    return ((p[0]>='a'&&p[0]<='z')||(p[0]>='A'&&p[0]<='Z')) && p[1]==':' && p[2]=='/';
}
static bool valid(const char *s) {
    if (!drive(s) || !s[3] || strlen(s)>=CAP || strpbrk(s+3,"\\:*?\"<>|")) return false;
    unsigned depth=0;
    for (const char *a=s+3; a; ) {
        const char *b=strchr(a,'/');
        size_t n=b?(size_t)(b-a):strlen(a);
        if (++depth>80 || !n || n>255 || *a=='.' || a[n-1]=='.' || a[n-1]==' ') return false;
        a=b?b+1:NULL;
    }
    return true;
}
int leaf_native_paths(void) { return 1; }
uint64_t leaf_absolute(const char *s,size_t n,char *out,size_t cap) {
    if (!n || n>=CAP || memchr(s,0,n)) return 0;
    char path[CAP]; memcpy(path,s,n); path[n]=0;
    for (char *p=path;*p;p++) if (*p=='\\') *p='/';
    if (*path=='/' || (!drive(path) && strchr(path,':'))) return 0;
    // GetFullPathNameW silently removes trailing dots and spaces. Reject
    // ambiguous components before normalization can select a different file.
    for (const char *p=path;p;) {
        const char *end=strchr(p,'/');
        size_t len=end?(size_t)(end-p):strlen(p);
        if (len && !(len==1 && *p=='.') && (p[len-1]=='.' || p[len-1]==' ')) return 0;
        p=end?end+1:NULL;
    }
    wchar_t w[CAP],full[CAP];
    if (!wide(path,w)) return 0;
    DWORD len=GetFullPathNameW(w,CAP,full,NULL);
    if (!len || len>=CAP) return 0;
    if (full[len-1]=='\\') full[len-1]=0;
    if (!utf8(full,path,CAP)) return 0;
    for (char *p=path;*p;p++) if (*p=='\\') *p='/';
    if (!valid(path) || strlen(path)>cap) return 0;
    memcpy(out,path,strlen(path)); return strlen(path);
}

// Open the reparse point itself. Compare the resolved handle name to prevent
// an intervening directory substitution from redirecting a read outside root.
static HANDLE checked_open(const char *path,DWORD access,DWORD extra,BY_HANDLE_FILE_INFORMATION *info,size_t base) {
    wchar_t w[CAP+8]=L"\\\\?\\",final[CAP+8];
    if (!valid(path) || !wide(path,w+4)) return INVALID_HANDLE_VALUE;
    // Only apply hidden-directory filtering inside the selected scope. The
    // OS may itself store user data below a hidden parent such as AppData.
    const wchar_t *relative=w+CAP+8;
    if (base) {
        int units=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,path,(int)base,NULL,0);
        if (!units) return INVALID_HANDLE_VALUE;
        relative=w+4+units;
    }
    w[6]='\\';
    for (wchar_t *p=w+7;*p;p++) {
        if (*p!='/') continue;
        *p=0; DWORD a=GetFileAttributesW(w); *p='\\';
        if (a==INVALID_FILE_ATTRIBUTES || (a&FILE_ATTRIBUTE_REPARSE_POINT) ||
            (p>=relative && (a&FILE_ATTRIBUTE_HIDDEN))) return INVALID_HANDLE_VALUE;
    }
    HANDLE h=CreateFileW(w,access,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,NULL,
        OPEN_EXISTING,FILE_FLAG_OPEN_REPARSE_POINT|FILE_FLAG_BACKUP_SEMANTICS|extra,NULL);
    if (h==INVALID_HANDLE_VALUE) return h;
    DWORD n=GetFinalPathNameByHandleW(h,final,CAP+8,FILE_NAME_NORMALIZED);
    if (!n || n>=CAP+8 || CompareStringOrdinal(w,-1,final,-1,TRUE)!=CSTR_EQUAL ||
        !GetFileInformationByHandle(h,info) || (info->dwFileAttributes&FILE_ATTRIBUTE_REPARSE_POINT) ||
        (!(info->dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY) && info->nNumberOfLinks!=1)) {
        CloseHandle(h); return INVALID_HANDLE_VALUE;
    }
    return h;
}
static bool inspect(const char *path,BY_HANDLE_FILE_INFORMATION *info) {
    HANDLE h=checked_open(path,0,0,info,0);
    if (h==INVALID_HANDLE_VALUE) return false;
    CloseHandle(h); return true;
}
static uint64_t read_bytes(const char *path,size_t base,void *buf,size_t cap) {
    BY_HANDLE_FILE_INFORMATION info;
    HANDLE h=checked_open(path,GENERIC_READ,0,&info,base);
    if (h==INVALID_HANDLE_VALUE) return UINT64_MAX;
    DWORD n=0;
    bool ok=!(info.dwFileAttributes&(FILE_ATTRIBUTE_DIRECTORY|FILE_ATTRIBUTE_HIDDEN)) && !info.nFileSizeHigh &&
        info.nFileSizeLow<=cap && ReadFile(h,buf,info.nFileSizeLow,&n,NULL) && n==info.nFileSizeLow;
    CloseHandle(h);
    return ok?n:UINT64_MAX;
}

typedef struct {
    char *path;
    bool oversized;
} Entry;
typedef struct {
    Entry entries[ENTRIES];
    size_t base,count;
    unsigned seen;
    uint64_t hash;
    bool collect;
    HANDLE cancelled;
} Scan;
static Scan active;
// The UI owns the most recent scan. The watcher never reads the live document list.
static struct {
    char path[CAP];
    bool folder;
    uint64_t hash, version;
} scanned;
static uint64_t observed(const char *path);

void leaf_release(void) {
    for (size_t i=0;i<active.count;i++) free(active.entries[i].path);
    memset(&active,0,sizeof active);
}
static void mix(Scan *s,const void *data,size_t len) {
    const unsigned char *p=data;
    while (len--) s->hash=(s->hash ^ *p++)*1099511628211ULL;
}
static bool markdown(const char *ext) {
    return ext && (!_stricmp(ext,".md") || !_stricmp(ext,".markdown"));
}
static bool image(const char *ext) {
    return ext && (!_stricmp(ext,".png") || !_stricmp(ext,".jpg") || !_stricmp(ext,".jpeg"));
}
static void fingerprint(Scan *s,const char *path,FILETIME when,DWORD size) {
    mix(s,path,strlen(path)); mix(s,&when,sizeof when); mix(s,&size,sizeof size);
}
// An editor may replace a document without changing either length or mtime.
// The initial UI scan and the observer's catch-up pass must agree on identity.
static void fingerprint_document(Scan *s,const char *path,const BY_HANDLE_FILE_INFORMATION *info) {
    fingerprint(s,path,info->ftLastWriteTime,info->nFileSizeLow);
    mix(s,&info->nFileIndexHigh,sizeof(DWORD));
    mix(s,&info->nFileIndexLow,sizeof(DWORD));
}
static bool keep(Scan *s,const char *path,const BY_HANDLE_FILE_INFORMATION *info) {
    if (!s->collect) return true;
    if (s->count>=ENTRIES) return false;
    Entry *entry=&s->entries[s->count];
    if (!(entry->path=_strdup(path))) return false;
    // Keep the key without opening large files for content. A live reload
    // needs to distinguish an unreadable document from a deleted document.
    entry->oversized=info->nFileSizeHigh || info->nFileSizeLow>1048576;
    s->count++;
    return true;
}
static bool visit(Scan *s,const char *path,unsigned depth,bool folder) {
    BY_HANDLE_FILE_INFORMATION info;
    if (!inspect(path,&info) || (info.dwFileAttributes&FILE_ATTRIBUTE_HIDDEN)) return depth!=0;
    if (!!(info.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY)!=folder) return false;
    if (!folder) {
        if (!markdown(strrchr(path,'.'))) return false;
        fingerprint_document(s,path,&info);
        return keep(s,path,&info);
    }
    wchar_t pattern[CAP+8]=L"\\\\?\\";
    if (!wide(path,pattern+4)) return false;
    for (wchar_t *p=pattern+4;*p;p++) if (*p=='/') *p='\\';
    wcscat_s(pattern,CAP+8,L"\\*");
    WIN32_FIND_DATAW data;
    HANDLE it=FindFirstFileW(pattern,&data);
    if (it==INVALID_HANDLE_VALUE) return GetLastError()==ERROR_FILE_NOT_FOUND;
    bool ok=true;
    do {
        if (!wcscmp(data.cFileName,L".") || !wcscmp(data.cFileName,L"..")) continue;
        if (s->cancelled && WaitForSingleObject(s->cancelled,0)==WAIT_OBJECT_0) { ok=false; break; }
        if (++s->seen>ENTRIES) { ok=false; break; }
        if (data.cFileName[0]=='.' || (data.dwFileAttributes&(FILE_ATTRIBUTE_REPARSE_POINT|FILE_ATTRIBUTE_HIDDEN))) continue;
        bool dir=(data.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY)!=0;
        if (dir && depth>=DEPTH) continue;
        char name[256],sub[CAP];
        if (!utf8(data.cFileName,name,sizeof name) || snprintf(sub,CAP,"%s/%s",path,name)>=CAP) continue;
        if (dir) {
            if (!visit(s,sub,depth+1,true)) { ok=false; break; }
            continue;
        }
        // Count every entry against the safety limit, but never open unrelated files.
        const char *ext=strrchr(name,'.');
        if (!markdown(ext)) {
            if (image(ext)) fingerprint(s,sub,data.ftLastWriteTime,data.nFileSizeLow);
            continue;
        }
        if (!inspect(sub,&info) || (info.dwFileAttributes&FILE_ATTRIBUTE_HIDDEN)) continue;
        fingerprint_document(s,sub,&info);
        if ((info.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY) || !keep(s,sub,&info)) { ok=false; break; }
    } while (FindNextFileW(it,&data));
    if (GetLastError()!=ERROR_NO_MORE_FILES) ok=false;
    FindClose(it); return ok;
}
static int compare(const void *a,const void *b) {
    return strcmp(((const Entry *)a)->path,((const Entry *)b)->path);
}
uint64_t leaf_scan(const char *s,size_t n,int single) {
    leaf_release();
    scanned.path[0]=0;
    if (!n || n>=CAP || memchr(s,0,n)) return 0;
    char path[CAP]; memcpy(path,s,n); path[n]=0;
    BY_HANDLE_FILE_INFORMATION info;
    if (!inspect(path,&info)) return 0;
    bool folder=(info.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY)!=0;
    if (single && folder) return 0;
    // Preserve changes that arrive while the UI is reading and indexing.
    scanned.version=observed(path);
    active.collect=true;
    active.base=folder?n+1:(size_t)(strrchr(path,'/')+1-path);
    if (!visit(&active,path,0,folder)) { leaf_release(); return 0; }
    strcpy_s(scanned.path,CAP,path);
    scanned.folder=folder;
    scanned.hash=active.hash;
    qsort(active.entries,active.count,sizeof(Entry),compare);
    return active.count;
}
uint64_t leaf_key(uint64_t i,char *out,size_t cap) {
    if (i>=active.count) return 0;
    const char *key=active.entries[i].path+active.base;
    size_t n=strlen(key); if (n>cap) return 0;
    memcpy(out,key,n); return n;
}
uint64_t leaf_read(uint64_t i,char *out,size_t cap) {
    if (i>=active.count) return UINT64_MAX;
    if (active.entries[i].oversized) return 0;
    return read_bytes(active.entries[i].path,active.base,out,cap);
}
// One observer per selected collection, owned by the GTK thread. Native reads,
// handle recovery and the compatibility scan never run inside GTK's timer.
typedef struct {
    char path[CAP],dir[CAP];
    wchar_t name[CAP];
    bool folder;
    HANDLE stop;
    volatile LONG refs;
    volatile LONG64 version;
    volatile LONG64 hash;
} Observer;
static Observer *watch;
static uint64_t observed(const char *path) {
    if (!watch || strcmp(watch->path,path)) return 0;
    return (uint64_t)InterlockedCompareExchange64(&watch->version,0,0);
}
static void release_observer(Observer *o) {
    if (!InterlockedDecrement(&o->refs)) {
        CloseHandle(o->stop);
        free(o);
    }
}
void leaf_watch_stop(void) {
    if (!watch) return;
    // The observer retains its own reference until pending IO has drained.
    SetEvent(watch->stop);
    release_observer(watch);
    watch=NULL;
}
static uint64_t metadata(const char *path,bool folder,HANDLE cancelled) {
    Scan s={0};
    s.cancelled=cancelled;
    return visit(&s,path,0,folder)?s.hash:0;
}

// A separate stream covers directory moves and hidden-attribute changes.
// Neither requires a reload unless the visible collection actually changed.
typedef struct {
    HANDLE dir;
    OVERLAPPED io;
    DWORD filter;
    DWORD bytes[4096];
    bool pending;
} Stream;
static bool arm(Stream *s,bool tree) {
    HANDLE event=s->io.hEvent;
    memset(&s->io,0,sizeof s->io);
    s->io.hEvent=event;
    ResetEvent(event);
    s->pending=ReadDirectoryChangesW(s->dir,s->bytes,sizeof s->bytes,tree,
                                     s->filter,NULL,&s->io,NULL)!=0;
    return s->pending;
}
static void disconnect(Stream *s) {
    if (s->pending) {
        DWORD ignored=0;
        // The kernel owns the OVERLAPPED and its buffer until completion.
        CancelIoEx(s->dir,&s->io);
        GetOverlappedResult(s->dir,&s->io,&ignored,TRUE);
    }
    if (s->dir && s->dir!=INVALID_HANDLE_VALUE) CloseHandle(s->dir);
    if (s->io.hEvent) CloseHandle(s->io.hEvent);
}
static bool relevant(const Observer *o,const Stream *s,const wchar_t *name,unsigned n) {
    if (!n || n>=CAP) return false;
    if (!o->folder) return CompareStringOrdinal(name,n,o->name,-1,TRUE)==CSTR_EQUAL;
    unsigned depth=0;
    const wchar_t *ext=NULL;
    for (unsigned i=0;i<n;i++) {
        if (name[i]==L'.') {
            if (!i || name[i-1]==L'\\') return false;
            ext=name+i;
        }
        if (name[i]==L'\\') { ++depth; ext=NULL; }
    }
    if (s->filter&FILE_NOTIFY_CHANGE_DIR_NAME) return depth<=DEPTH;
    if (depth>DEPTH || !ext) return false;
    // FILE_NOTIFY_INFORMATION names have a byte length, not a terminator.
    char suffix[10];
    size_t len=(size_t)(name+n-ext);
    if (len>=sizeof suffix) return false;
    for (size_t i=0;i<len;i++) {
        if (ext[i]>127) return false;
        suffix[i]=(char)ext[i];
    }
    suffix[len]=0;
    return markdown(suffix) || image(suffix);
}
static bool changed(const Observer *o,const Stream *s,DWORD count) {
    const DWORD header=offsetof(FILE_NOTIFY_INFORMATION,FileName);
    // On overflow Windows loses the record set. A single full reload will
    // reconcile it, using the usual safe collection and bounded reads.
    if (!count || count>sizeof s->bytes) return true;
    for (DWORD offset=0;offset<count;) {
        if (count-offset<header) return true;
        const FILE_NOTIFY_INFORMATION *item=(const void *)((const BYTE *)s->bytes+offset);
        if (item->FileNameLength>count-offset-header || item->FileNameLength%sizeof(wchar_t)) return true;
        unsigned n=item->FileNameLength/sizeof(wchar_t);
        if (relevant(o,s,item->FileName,n)) return true;
        DWORD next=item->NextEntryOffset;
        if (!next) break;
        if (next<header || next%4 || next>=count-offset) return true;
        offset+=next;
    }
    return false;
}
static void reconcile(Observer *o) {
    uint64_t hash=metadata(o->path,o->folder,o->stop);
    if ((uint64_t)InterlockedExchange64(&o->hash,(LONG64)hash)!=hash)
        InterlockedIncrement64(&o->version);
}
static bool same_file(const BY_HANDLE_FILE_INFORMATION *a,const BY_HANDLE_FILE_INFORMATION *b) {
    return a->dwVolumeSerialNumber==b->dwVolumeSerialNumber &&
        a->nFileIndexHigh==b->nFileIndexHigh && a->nFileIndexLow==b->nFileIndexLow;
}
static void listen_for_changes(Observer *o) {
    DWORD count=o->folder?2:1;
    HANDLE handles[3]={o->stop};
    Stream streams[2]={0};
    streams[0].filter=FILE_NOTIFY_CHANGE_FILE_NAME|FILE_NOTIFY_CHANGE_SIZE|FILE_NOTIFY_CHANGE_LAST_WRITE;
    if (!o->folder) streams[0].filter|=FILE_NOTIFY_CHANGE_ATTRIBUTES;
    streams[1].filter=FILE_NOTIFY_CHANGE_DIR_NAME|FILE_NOTIFY_CHANGE_ATTRIBUTES;
    BY_HANDLE_FILE_INFORMATION identity={0};
    for (DWORD i=0;i<count;i++) {
        if (WaitForSingleObject(o->stop,0)!=WAIT_TIMEOUT) goto done;
        Stream *s=&streams[i];
        BY_HANDLE_FILE_INFORMATION info;
        s->dir=checked_open(o->dir,FILE_LIST_DIRECTORY,FILE_FLAG_OVERLAPPED,&info,0);
        if (s->dir==INVALID_HANDLE_VALUE || !(info.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY)) goto done;
        if (!i) identity=info;
        else if (!same_file(&identity,&info)) goto done;
        handles[i+1]=s->io.hEvent=CreateEventW(NULL,TRUE,FALSE,NULL);
        if (!handles[i+1] || !arm(s,o->folder)) goto done;
    }
    // Cover edits made between collecting the initial snapshot and arming.
    reconcile(o);
    ULONGLONG next=GetTickCount64()+2000,folders_due=0;
    for (;;) {
        ULONGLONG now=GetTickCount64();
        if (folders_due && now>=folders_due) {
            // Coalesce directory churn. Only a changed collection merits a
            // reindex; empty folders and unrelated subtrees are common.
            reconcile(o);
            folders_due=0;
            now=GetTickCount64();
        }
        if (now>=next) {
            // ReadDirectoryChangesW does not notify moves of the root itself.
            BY_HANDLE_FILE_INFORMATION current;
            if (!inspect(o->dir,&current) || !same_file(&current,&identity)) {
                InterlockedIncrement64(&o->version);
                break;
            }
            next=now+2000;
        }
        ULONGLONG deadline=folders_due && folders_due<next?folders_due:next;
        DWORD result=WaitForMultipleObjects(count+1,handles,FALSE,(DWORD)(deadline-now));
        if (result==WAIT_TIMEOUT) continue;
        if (!result || result>count) break;
        Stream *s=&streams[result-1];
        DWORD n=0;
        bool ok=GetOverlappedResult(s->dir,&s->io,&n,FALSE)!=0;
        s->pending=false;
        if (!ok) {
            if (GetLastError()==ERROR_NOTIFY_ENUM_DIR) InterlockedIncrement64(&o->version);
            break;
        }
        if (changed(o,s,n)) {
            if ((s->filter&FILE_NOTIFY_CHANGE_DIR_NAME) && n) {
                if (!folders_due) folders_due=GetTickCount64()+100;
            } else InterlockedIncrement64(&o->version);
        }
        if (!arm(s,o->folder)) break;
    }
done:
    for (DWORD i=0;i<count;i++) disconnect(&streams[i]);
}
static DWORD WINAPI observer_thread(void *arg) {
    Observer *o=arg;
    do {
        listen_for_changes(o);
        if (WaitForSingleObject(o->stop,0)!=WAIT_TIMEOUT) break;
        // Unsupported volumes or missing directories: a low-frequency metadata
        // pass also detects when an editor recreates the selected path.
        reconcile(o);
    } while (WaitForSingleObject(o->stop,2000)==WAIT_TIMEOUT);
    release_observer(o);
    return 0;
}

uint64_t leaf_stamp(const char *path,bool *folder,bool initial) {
    if (!path || !*path || !folder) return 0;
    if (!initial) return observed(path);
    const bool loaded=!strcmp(path,scanned.path);
    if (loaded) *folder=scanned.folder;
    else {
        BY_HANDLE_FILE_INFORMATION info;
        if (!inspect(path,&info)) return 0;
        *folder=(info.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY)!=0;
    }
    bool reuse=watch && !strcmp(path,watch->path) && watch->folder==*folder;
    uint64_t version=reuse?(loaded?scanned.version:observed(path)):0;
    scanned.path[0]=0;
    if (reuse) {
        if (loaded) InterlockedExchange64(&watch->hash,(LONG64)scanned.hash);
        return version;
    }
    leaf_watch_stop();
    Observer *o=calloc(1,sizeof *o);
    if (!o) return 0;
    o->folder=*folder;
    o->hash=(LONG64)(loaded?scanned.hash:metadata(path,*folder,NULL));
    strcpy_s(o->path,CAP,path); strcpy_s(o->dir,CAP,path);
    if (!o->folder) {
        char *last=strrchr(o->dir,'/');
        if (!last || !wide(last+1,o->name)) { free(o); return 0; }
        *last=0;
    }
    o->stop=CreateEventW(NULL,TRUE,FALSE,NULL);
    if (!o->stop) { free(o); return 0; }
    o->refs=2;
    HANDLE thread=CreateThread(NULL,0,observer_thread,o,0,NULL);
    if (!thread) { CloseHandle(o->stop); free(o); return 0; }
    CloseHandle(thread);
    watch=o;
    return 0;
}

unsigned char *leaf_asset(const char *root,const char *doc,const char *key,size_t *size,size_t cap) {
    BY_HANDLE_FILE_INFORMATION info;
    *size=0;
    if (!inspect(root,&info) || (info.dwFileAttributes&FILE_ATTRIBUTE_HIDDEN)) return NULL;
    char path[CAP]; strcpy_s(path,CAP,root);
    if (!(info.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY)) {
        char *p=strrchr(path,'/');
        if (!p || strcmp(p+1,doc)) return NULL;
        *p=0;
    }
    size_t base=strlen(path)+1;
    if (base+strlen(key)+1>CAP) return NULL;
    strcat_s(path,CAP,"/"); strcat_s(path,CAP,key);
    if (!inspect(path,&info) || info.nFileSizeHigh || !info.nFileSizeLow || info.nFileSizeLow>cap) return NULL;
    unsigned char *buf=malloc(info.nFileSizeLow);
    if (!buf) return NULL;
    if (read_bytes(path,base,buf,info.nFileSizeLow)!=info.nFileSizeLow) { free(buf); return NULL; }
    *size=info.nFileSizeLow;
    return buf;
}
int leaf_state_path(char *out,size_t cap) {
    wchar_t w[CAP]; char base[CAP];
    DWORD n=GetEnvironmentVariableW(L"LOCALAPPDATA",w,CAP);
    if (!n || n>=CAP-32 || !utf8(w,base,CAP)) return 0;
    for (char *p=base;*p;p++) if (*p=='\\') *p='/';
    BY_HANDLE_FILE_INFORMATION info;
    if (!inspect(base,&info)) return 0;
    // Retain the original profile so upgrades use the same library and preferences.
    wcscat_s(w,CAP,L"\\Leaf");
    if (!CreateDirectoryW(w,NULL) && GetLastError()!=ERROR_ALREADY_EXISTS) return 0;
    strcat_s(base,CAP,"/Leaf");
    if (!inspect(base,&info) || !(info.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY)) return 0;
    if (snprintf(out,cap,"%s/library.sqlite3",base)>=(int)cap) return 0;
    wcscat_s(w,CAP,L"\\library.sqlite3");
    HANDLE h=CreateFileW(w,GENERIC_READ|GENERIC_WRITE,FILE_SHARE_READ|FILE_SHARE_WRITE,NULL,
                         OPEN_ALWAYS,FILE_FLAG_OPEN_REPARSE_POINT,NULL);
    if (h==INVALID_HANDLE_VALUE) return 0;
    CloseHandle(h);
    const char *suffix[]={"","-wal","-shm","-journal"};
    for (int i=0;i<4;i++) {
        char path[CAP]; if (snprintf(path,CAP,"%s%s",out,suffix[i])>=CAP || !wide(path,w)) return 0;
        if (i && GetFileAttributesW(w)==INVALID_FILE_ATTRIBUTES && GetLastError()==ERROR_FILE_NOT_FOUND) continue;
        if (!inspect(path,&info) || (info.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY)) return 0;
    }
    return 1;
}
