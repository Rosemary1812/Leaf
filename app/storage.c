/* A single GTK-thread SQLite connection. Blood supplies the SQL and values.
   Use the stable runtime ABI, just as signals.c does for GTK. */
#ifdef __APPLE__
#define _DARWIN_C_SOURCE 1
#else
#define _GNU_SOURCE
#endif
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#ifndef _WIN32
#include <unistd.h>
#else
#define PATH_MAX 4097
extern int leaf_state_path(char *,size_t);
#endif

typedef struct sqlite3 sqlite3;
typedef struct sqlite3_stmt sqlite3_stmt;
extern int sqlite3_open_v2(const char *, sqlite3 **, int, const char *);
extern int sqlite3_close_v2(sqlite3 *);
extern int sqlite3_busy_timeout(sqlite3 *, int);
extern int sqlite3_exec(sqlite3 *, const char *, int (*)(void *,int,char **,char **), void *, char **);
extern int sqlite3_prepare_v2(sqlite3 *, const char *, int, sqlite3_stmt **, const char **);
extern int sqlite3_finalize(sqlite3_stmt *);
extern int sqlite3_step(sqlite3_stmt *);
extern int sqlite3_bind_int64(sqlite3_stmt *, int, long long);
extern int sqlite3_bind_text(sqlite3_stmt *, int, const char *, int, void (*)(void *));
extern long long sqlite3_column_int64(sqlite3_stmt *, int);
extern const unsigned char *sqlite3_column_text(sqlite3_stmt *, int);
extern int sqlite3_column_bytes(sqlite3_stmt *, int);
enum { OPEN_RW = 2, OPEN_CREATE = 4, OPEN_NOFOLLOW = 0x01000000 };
static sqlite3 *db;
static int on_disk;

#ifdef _WIN32
#define state_path leaf_state_path
#else
int leaf_native_paths(void) { return 0; }
uint64_t leaf_absolute(const char *s,size_t n,char *o,size_t c) { return 0; }
uint64_t leaf_scan(const char *s,size_t n,int single) { return 0; }
uint64_t leaf_key(uint64_t i,char *o,size_t c) { return 0; }
uint64_t leaf_read(uint64_t i,char *o,size_t c) { return 0; }
void leaf_release(void) {}
static int safe_file(const struct stat *st) {
    return S_ISREG(st->st_mode) && st->st_uid == geteuid() &&
           st->st_nlink == 1 && !(st->st_mode & 0077);
}

/* Pin every component. Do not chmod, truncate or follow pre-existing entries.
   SQLite repeats its own no-follow check when reopening the validated file. */
static int state_path(char *out, size_t cap) {
    const char *base = getenv("XDG_STATE_HOME"), *suffix = "/leaf";
    if (!base || !*base) {
        base = getenv("HOME");
#ifdef __APPLE__
        suffix = "/Library/Application Support/Bloodslide";
#else
        suffix = "/.local/state/leaf";
#endif
    }
    char dirs[PATH_MAX];
    if (!base || base[0]!='/' || !base[1] ||
        (size_t)snprintf(dirs,sizeof dirs,"%s%s",base,suffix) >= sizeof dirs ||
        (size_t)snprintf(out,cap,"%s/library.sqlite3",dirs) >= cap) return 0;
    int dir = open("/",O_RDONLY|O_DIRECTORY|O_CLOEXEC), ok = 0;
    if (dir < 0) return 0;
    struct stat st;
    char *save = NULL;
    for (char *part=strtok_r(dirs,"/",&save); part; part=strtok_r(NULL,"/",&save)) {
        if (!strcmp(part,".") || !strcmp(part,"..")) goto done;
        /* Existing ancestors can be on a read-only system volume. */
        const int flags = O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC;
        int next = openat(dir,part,flags);
        if (next<0 && errno==ENOENT) {
            if (mkdirat(dir,part,0700) && errno!=EEXIST) goto done;
            next = openat(dir,part,flags);
        }
        if (next < 0) goto done;
        close(dir);
        dir = next;
        if (fstat(dir,&st) || (st.st_uid!=0 && st.st_uid!=geteuid()) ||
            ((st.st_mode&0022) && !(st.st_mode&S_ISVTX))) goto done;
    }
    if (st.st_uid!=geteuid() || (st.st_mode&0077)) goto done;
    const char *names[] = {"library.sqlite3", "library.sqlite3-wal",
                           "library.sqlite3-shm", "library.sqlite3-journal"};
    for (size_t i=0;i<sizeof names/sizeof names[0];i++) {
        if (fstatat(dir,names[i],&st,AT_SYMLINK_NOFOLLOW)==0) {
            if (!safe_file(&st)) goto done;
        } else if (errno!=ENOENT) goto done;
    }
    int fd = openat(dir,names[0],O_RDWR|O_CREAT|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC,0600);
    if (fd >= 0) {
        ok = !fstat(fd,&st) && safe_file(&st);
        close(fd);
    }
done:
    close(dir);
    return ok;
}

#endif
void leaf_store_close(void) {
    if (db) sqlite3_close_v2(db);
    db = NULL;
    on_disk = 0;
}
int leaf_store_open(int memory) {
    char path[PATH_MAX];
    leaf_store_close();
    if (!memory && !state_path(path,sizeof path)) return 0;
    int flags = OPEN_RW | (memory ? OPEN_CREATE : OPEN_NOFOLLOW);
    if (sqlite3_open_v2(memory ? ":memory:" : path,&db,flags,NULL)) {
        leaf_store_close();
        return 0;
    }
    sqlite3_busy_timeout(db,500);
    on_disk = !memory;
    return 1;
}
int leaf_store_persistent(void) { return on_disk; }
int leaf_store_exec(const char *sql) {
    return db && !sqlite3_exec(db,sql,NULL,NULL,NULL);
}
uint64_t leaf_store_prepare(const char *sql) {
    sqlite3_stmt *s = NULL;
    if (db) sqlite3_prepare_v2(db,sql,-1,&s,NULL);
    return (uintptr_t)s;
}
void leaf_store_finish(sqlite3_stmt *s) { sqlite3_finalize(s); }
int leaf_store_step(sqlite3_stmt *s) { return s ? sqlite3_step(s) : -1; }
int leaf_store_text(sqlite3_stmt *s, int i, const char *p, size_t n) {
    return s && n<=INT_MAX && !sqlite3_bind_text(s,i,p ? p : "",(int)n,(void (*)(void *))-1);
}
int leaf_store_number(sqlite3_stmt *s, int i, uint64_t n) {
    return s && n<=INT64_MAX && !sqlite3_bind_int64(s,i,(long long)n);
}
uint64_t leaf_store_value(sqlite3_stmt *s, int i) {
    long long n = sqlite3_column_int64(s,i);
    return n<0 ? 0 : (uint64_t)n;
}
uint64_t leaf_store_column(sqlite3_stmt *s, int i, unsigned char *buf, size_t cap) {
    const unsigned char *p = sqlite3_column_text(s,i);
    int n = sqlite3_column_bytes(s,i);
    if (!p || n<=0 || (size_t)n>cap || memchr(p,0,(size_t)n)) return 0;
    memcpy(buf,p,(size_t)n);
    return (uint64_t)n;
}
uint64_t leaf_store_cwd(char *buf, size_t cap) {
#ifdef _WIN32
    return 0;
#else
    return getcwd(buf,cap) ? strlen(buf) : 0;
#endif
}
