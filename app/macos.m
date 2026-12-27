// Quartz owns the windows and event loop. AppKit provides Finder integration,
// a menu bar and native dialogs without starting a second application loop.
#import <AppKit/AppKit.h>
#include "macos.h"

extern NSEvent *gdk_quartz_event_get_nsevent(void *);
extern void g_set_application_name(const char *);

void leaf_mac_environment(void) {
    @autoreleasepool {
        g_set_application_name("Bloodslide");
        NSBundle *bundle = NSBundle.mainBundle;
        if (![bundle.bundleIdentifier isEqualToString:@"org.rosemary1812.Bloodslide"]) return;
        // Always use this copy's resources, even after moving or renaming the app.
        NSString *r = bundle.resourcePath;
        NSDictionary *paths = @{
            @"GTK_DATA_PREFIX": r, @"GTK_EXE_PREFIX": r,
            @"XDG_DATA_DIRS": [r stringByAppendingPathComponent:@"share"],
            @"GSETTINGS_SCHEMA_DIR": [r stringByAppendingPathComponent:@"share/glib-2.0/schemas"],
            @"GDK_PIXBUF_MODULE_FILE": [r stringByAppendingPathComponent:@"loaders.cache"],
            @"GTK_IM_MODULE_FILE": [r stringByAppendingPathComponent:@"immodules.cache"],
            @"LIBTHAI_DICTDIR": [r stringByAppendingPathComponent:@"share/libthai"],
        };
        for (NSString *key in paths)
            setenv(key.UTF8String, [paths[key] fileSystemRepresentation], 1);
        setenv("GTK_IM_MODULE", "quartz", 1);
        setenv("GSETTINGS_BACKEND", "memory", 1);
    }
}

@interface BloodslideDelegate : NSObject <NSApplicationDelegate>
@end

@implementation BloodslideDelegate
- (BOOL)applicationSupportsSecureRestorableState:(NSApplication *)app { return YES; }
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app {
    // Return through the reader's event loop to persist progress and close SQLite.
    leaf_emit(1);
    return NSTerminateCancel;
}
- (void)application:(NSApplication *)app openFiles:(NSArray<NSString *> *)paths {
    BOOL accepted = paths.count == 1 && leaf_open_file(paths.firstObject.fileSystemRepresentation);
    [app replyToOpenOrPrint:accepted ? NSApplicationDelegateReplySuccess : NSApplicationDelegateReplyFailure];
}
- (void)readerAction:(NSMenuItem *)item { leaf_emit((uint32_t)item.tag); }
// No fixed target on Edit items. Native text fields (e.g. in an open panel)
// receive these commands first, with GTK as the application-level fallback.
- (void)selectAll:(id)sender { leaf_edit('a', 1); }
- (void)cut:(id)sender { leaf_edit('x', 1); }
- (void)copy:(id)sender { leaf_edit('c', 1); }
- (void)paste:(id)sender { leaf_edit('v', 1); }
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if (item.action == @selector(selectAll:)) return leaf_edit('a', 0);
    if (item.action == @selector(cut:)) return leaf_edit('x', 0);
    if (item.action == @selector(copy:)) return leaf_edit('c', 0);
    if (item.action == @selector(paste:)) return leaf_edit('v', 0);
    return YES;
}
@end

static BloodslideDelegate *delegate;

static NSMenu *submenu(NSMenu *bar, NSString *title) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:title];
    NSMenuItem *item = [bar addItemWithTitle:title action:NULL keyEquivalent:@""];
    item.submenu = menu;
    return menu;
}

// Use the same event IDs as GTK's key and button callbacks in signals.c.
static void action(NSMenu *menu, NSString *title, NSString *key, NSInteger tag, NSEventModifierFlags extra) {
    NSMenuItem *item = [menu addItemWithTitle:title action:@selector(readerAction:) keyEquivalent:key];
    item.keyEquivalentModifierMask = NSEventModifierFlagCommand | extra;
    item.target = delegate;
    item.tag = tag;
}

void leaf_mac_start(void) {
    @autoreleasepool {
        delegate = [BloodslideDelegate new];
        NSApp.delegate = delegate;
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSMenu *bar = [NSMenu new];
        NSMenu *app = submenu(bar, @"Bloodslide");
        [app addItemWithTitle:@"关于 Bloodslide" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
        [app addItem:NSMenuItem.separatorItem];
        [app addItemWithTitle:@"隐藏 Bloodslide" action:@selector(hide:) keyEquivalent:@"h"];
        action(app, @"退出 Bloodslide", @"q", 1, 0);

        NSMenu *file = submenu(bar, @"文件");
        action(file, @"打开 Markdown…", @"o", 2, 0);
        action(file, @"打开文件夹…", @"O", 3, 0);
        action(file, @"重新加载", @"r", 41, 0);
        [file addItem:NSMenuItem.separatorItem];
        action(file, @"关闭窗口", @"w", 1, 0);

        NSMenu *edit = submenu(bar, @"编辑");
        [edit addItemWithTitle:@"剪切" action:@selector(cut:) keyEquivalent:@"x"];
        [edit addItemWithTitle:@"复制" action:@selector(copy:) keyEquivalent:@"c"];
        [edit addItemWithTitle:@"粘贴" action:@selector(paste:) keyEquivalent:@"v"];
        [edit addItemWithTitle:@"全选" action:@selector(selectAll:) keyEquivalent:@"a"];

        NSMenu *read = submenu(bar, @"阅读");
        action(read, @"查找本文", @"f", 35, 0);
        action(read, @"查找下一处", @"g", 13, 0);
        action(read, @"查找上一处", @"G", 14, 0);
        action(read, @"搜索文集", @"k", 0x10000 + 'k', 0);
        [read addItem:NSMenuItem.separatorItem];
        action(read, @"后退", @"[", 31, 0);
        action(read, @"前进", @"]", 32, 0);
        action(read, @"切换收藏", @"d", 22, 0);
        action(read, @"文档", @"1", 19, 0);
        action(read, @"最近", @"2", 20, 0);
        action(read, @"收藏", @"3", 21, 0);

        NSMenu *view = submenu(bar, @"显示");
        action(view, @"阅读设置", @"t", 23, 0);
        action(view, @"放大文字", @"=", 10, 0);
        action(view, @"缩小文字", @"-", 9, 0);
        action(view, @"恢复默认排版", @"0", 28, 0);
        [view addItem:NSMenuItem.separatorItem];
        action(view, @"切换文档栏", @"b", 11, 0);
        action(view, @"切换目录", @"", 12, 0);
        action(view, @"切换深浅模式", @"", 8, 0);
        action(view, @"切换全屏阅读", @"f", 33, NSEventModifierFlagControl);
        NSApp.mainMenu = bar;
        [NSApp finishLaunching];
    }
}

int leaf_mac_key(void *event) {
    @autoreleasepool {
        // GTK consumes keyDown before NSApp sees it. Forward only Command
        // equivalents, once, and leave all unmatched events with the widget.
        NSEvent *native = gdk_quartz_event_get_nsevent(event);
        return native.type == NSEventTypeKeyDown && [NSApp.mainMenu performKeyEquivalent:native];
    }
}

void leaf_mac_size(int *width, int *height) {
    @autoreleasepool {
        // GTK Quartz and AppKit both use points, including on Retina displays.
        NSRect area = NSScreen.mainScreen.visibleFrame;
        int w = MAX(350, (int)area.size.width - 32);
        int h = MAX(330, (int)area.size.height - 60);
        *width = MIN(w, MAX(350, *width > 0 ? *width : 1280));
        *height = MIN(h, MAX(330, *height > 0 ? *height : 840));
    }
}

void leaf_mac_appearance(int dark) {
    @autoreleasepool {
        NSApp.appearance = [NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    }
}

int leaf_mac_confirm_clear(void) {
    @autoreleasepool {
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"清空阅读记录？";
        alert.informativeText = @"将移除最近文档、阅读进度和本地全文索引。收藏、外观设置和原文件都会保留。";
        [alert addButtonWithTitle:@"取消"];
        [alert addButtonWithTitle:@"清空"].hasDestructiveAction = YES;
        return [alert runModal] == NSAlertSecondButtonReturn;
    }
}
