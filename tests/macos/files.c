/* Run in a disposable directory. Exercise the native storage and media
   boundaries without a display, including the real SQLite and GLib runtimes. */
#undef NDEBUG
#include "../../app/storage.c"
#include "../../app/media.c"
#include <assert.h>

static unsigned changes;
int leaf_px(int n) { return n; }
void leaf_emit(uint32_t event) {
    assert(event==41);
    changes++;
}

static void write_file(const char *path, const char *text) {
    FILE *f=fopen(path,"wx");
    assert(f && fputs(text,f)>=0 && fclose(f)==0);
}

static void check_storage(const char *home) {
    assert(setenv("HOME",home,1)==0 && unsetenv("XDG_STATE_HOME")==0);
#ifdef __APPLE__
    const char *db_dir="Library/Application Support/Bloodslide";
#else
    const char *db_dir=".local/state/leaf";
#endif
    assert(leaf_store_open(0) && leaf_store_persistent());
    assert(leaf_store_exec("CREATE TABLE shelf(name TEXT); INSERT INTO shelf VALUES('书库');"));
    leaf_store_close();
    struct stat st;
    assert(lstat(db_dir,&st)==0 && S_ISDIR(st.st_mode) && !(st.st_mode&0077));
    assert(chdir(db_dir)==0);
    assert(lstat("library.sqlite3",&st)==0 && safe_file(&st));
    assert(leaf_store_open(0) && leaf_store_exec("SELECT name FROM shelf;"));
    leaf_store_close();

    assert(symlink("library.sqlite3","library.sqlite3-wal")==0);
    assert(!leaf_store_open(0) && unlink("library.sqlite3-wal")==0);
    assert(link("library.sqlite3","shared")==0 && !leaf_store_open(0));
    assert(unlink("shared")==0 && chmod(".",0755)==0 && !leaf_store_open(0));
    assert(leaf_store_open(1) && !leaf_store_persistent());
    leaf_store_close();

    assert(chmod(".",0700)==0 && chdir(home)==0 && setenv("XDG_STATE_HOME",home,1)==0);
    assert(symlink(db_dir,"leaf")==0 && !leaf_store_open(0) && unlink("leaf")==0);
    assert(leaf_store_open(0) && lstat("leaf/library.sqlite3",&st)==0 && safe_file(&st));
    leaf_store_close();
}

static void check_media(void) {
    assert(mkdir("选择 目录",0700)==0 && chdir("选择 目录")==0 && mkdir("图片",0700)==0);
    write_file("一.md","# A");
    write_file("图片/示例.png","asset");
    write_file("../other.png","outside");
    assert(symlink("图片","alias")==0 && symlink("../other.png","link.png")==0);
    assert(link("../other.png","hard.png")==0);
    char root[PATH_MAX], file[PATH_MAX];
    assert(getcwd(root,sizeof root) && realpath("一.md",file));
    int fd=asset_fd(root,"一.md","图片/示例.png");
    assert(fd>=0 && close(fd)==0);
    fd=asset_fd(file,"一.md","图片/示例.png");
    assert(fd>=0 && close(fd)==0);
    assert(asset_fd(file,"other.md","图片/示例.png")<0);
    assert(asset_fd(root,"一.md","../other.png")<0);
    assert(asset_fd(root,"一.md","alias/示例.png")<0);
    assert(asset_fd(root,"一.md","link.png")<0);
    assert(asset_fd(root,"一.md","hard.png")<0);

    /* Subsecond edits of the same size must still affect the fingerprint. */
    struct stat st;
    assert(lstat(file,&st)==0);
    uint64_t stamp=sample(0,file,&st);
#ifdef __APPLE__
    st.st_mtimespec.tv_nsec ^= 1;
#else
    st.st_mtim.tv_nsec ^= 1;
#endif
    assert(sample(0,file,&st)!=stamp);

    leaf_media_watch(root);
    assert(monitor.folder && monitor.stamp);
    write_file("replacement","# B");
    assert(rename("replacement","一.md")==0);
    poll_changes(NULL);
    assert(!changes && monitor.pending);
    poll_changes(NULL);
    assert(changes==1 && !monitor.pending);
    leaf_media_watch(file);
    assert(!monitor.folder && monitor.stamp);
    assert(unlink("一.md")==0);
    poll_changes(NULL);
    poll_changes(NULL);
    assert(changes==2);
    leaf_media_watch(NULL);
}

int main(void) {
    char temp[]="fs-test-XXXXXX",home[PATH_MAX];
    assert(mkdtemp(temp) && chdir(temp)==0 && getcwd(home,sizeof home));
    check_storage(home);
    check_media();
    puts("PASS private SQLite state, unsafe paths, local asset access and debounced file changes");
    return 0;
}
