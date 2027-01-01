# qlstik 桌面工程（Qt Widgets 移植版）—— 镜像 ../qldox/qltox.pro 的跨 Qt3/4/6 写法
# 编译优先级：Qt3 → Qt4 → Qt6（同一个 .pro，三套脚本）
#
# 依赖（include 由各 .pri 提供）：
#   ../stikcommon/stikcommon.pri  → 共享非 UI 层（按批次迁入）+ 折叠
#                                    ../myvendor/myvendor.pri 与 qldox.pri
#                                    （qldox.pri → ../qldox 即 ../doxhttpd/qltox，
#                                      只取 cJSON + eventpoller 的 curl 异步引擎）
#   ../qlcomp/qlite.pri           → 壳组件（LimeStyle / FramelessHelper / 托盘 / emoji /
#                                    ThemeManager / ConfigDialog / translator …）
#
# qlstik 自带的 Qt3 垫片层随批次按需引入（批次 2 迁入首个网络模块时才建），
# 不做全局 -include 预包含：qlcomp 自身已是 Qt3 干净的小写头（QT3_BUILD 分支），
# 批次 0a 无共享模块，暂不需要任何垫片。

TEMPLATE = app
TARGET = qlstik
# 207 多状态响应解析**不再用 QDom**：走 stikcommon/dav207pugi.cpp（pugixml）。
# 原先挂 xml 模块（QDomDocument）是因为 Qt3 的 QDom 与 QString 编码语义不一致、
# 且 elementsByTagName 只比本地名忽略命名空间，实测把 /dir/笔记.txt 污染成
# /dir/笔记.txt<U+006C>。故摘掉 xml 模块，少一个 Qt 依赖。
QT = core gui widgets network
# QtConcurrent：stickerstore 的迁移/安装异步任务用（Qt4.4 引入）。但 stickerstore
# 仅在 Qt3/Qt≥5 挂载（Qt4 语法不兼容，见下），Qt3 侧走 stikcommon/qconcurrent_shim.h
# 的等价实现，故只在 Qt≥5 追加真实模块。Qt3 的 qmake 会把 QT += concurrent 当未知
# 模块报错；Qt4 加了也无人使用、徒增 -lQtConcurrent 依赖。见移植计划批次 5。
!lessThan(QT_VERSION, 5.0.0): QT += concurrent
# Qt 私有模块：stickerstore.cpp 的 Qt4+ 分支直接 include 原件
# <QtCore/private/qzipreader_p.h>（Qt3 走 stikcommon/qzipreader_shim.h）。anystik
# 侧链接 Qt6::CorePrivate（CMakeLists:156）。core-private 模块 Qt5 起可用，且
# stickerstore 仅 Qt3/Qt≥5 挂载，故 ≥5 时补上。
!lessThan(QT_VERSION, 5.0.0): QT += core-private
CONFIG += moc
CONFIG += sdk_no_version_check

VERSION = 0.6.0

QLSTIK_DIR = $$PWD

GIT_COMMIT = $$system(git -C $$PWD rev-parse --short=7 HEAD 2>/dev/null)
isEmpty(GIT_COMMIT): GIT_COMMIT = unknown
DEFINES += GIT_COMMIT=$$GIT_COMMIT

GIT_DIRTY = $$system(git -C $$PWD status --porcelain 2>/dev/null)
!isEmpty(GIT_DIRTY): DEFINES += GIT_DIRTY

QMAKE_MACOSX_DEPLOYMENT_TARGET = 11.7

# moc / obj 平铺在 build 目录（镜像 qltox.pro）
MOC_DIR = .
OBJECTS_DIR = .

# ══ 共享层（stikcommon 聚合 myvendor + qldox）══
include(../stikcommon/stikcommon.pri)

# ══ 壳组件 ══
INCLUDEPATH += ../qlcomp
include(../qlcomp/qlite.pri)

# 注意：必须用 += 而非 =。qlite.pri 在上面的 include 里已用 += 追加了壳组件的
# SOURCES/HEADERS，用 = 会把它清空。
SOURCES += \
    src/main.cpp \
    src/mainwindow.cpp \
    src/config.cpp \
    src/page.cpp \
    src/pagemanager.cpp \
    src/settingspage.cpp \
    src/stickerlistpage.cpp \
    src/stickerops.cpp \
    src/stickerclipboard.cpp \
    src/stickerpreviewoverlay.cpp \
    src/stickerpaste.cpp \
    # 批次 5：StickerStore（贴纸库门面）——整文件从 anystik/src 平移。见下方
    # Qt3/Qt≥5 条件块挂载（Qt4 语法不兼容：PMF connect / errorOccurred /
    # QtConcurrent .then）。依赖 stikcommon 批次 5 垫片与 eifreader/
    # pack_meta_store/jsonl_lww_store/builtinsources。
    # OpenSSH openbsd-compat sha1（BSD API SHA1Init/Update/Final，与现有
    # SHA1_* 不同名零冲突）。双实现并存、只编不接，供后续切换/对照。
    # 默认不覆盖传入内存（无条件栈拷贝）；现用 qlcomp/qlcomp 侧 sha1 默认会
    # 覆盖（靠 -DSHA1HANDSOFF 兜底）。见 vendor/vendorinfos.md。
    ../vendor/openssh-sha1/sha1_ossh.c \
    $$STIKCOMMON_SOURCES

HEADERS += \
    src/mainwindow.h \
    src/config.h \
    src/buildinfo.h \
    src/page.h \
    src/pagemanager.h \
    src/settingspage.h \
    src/stickerlistpage.h \
    src/stickerops.h \
    src/stickerclipboard.h \
    src/stickerpreviewoverlay.h \
    src/stickerpaste.h \
    $$STIKCOMMON_HEADERS

# ── DAV 同步适配层 + 进度弹窗（批次 P3/P4）+ 表情包目录页 ──
# davsource.cpp 实现 stikcommon/davlocalsource.h 的九方法；syncprogressdialog.*
# 是 qlstik 同步进度弹窗（依赖 SyncEngine）。二者依赖的 davbisync.cpp 在
# stikcommon.pri 仅在 Qt3 / Qt≥5 挂载（Qt4 跳过：其上 davbisync 依赖 qwebdavlite
# 的 Qt5 语法）。故同条件挂载，否则 Qt4 链接缺符号（适配层：基类 vtable；
# 弹窗：SyncEngine）。stickerlistpage.cpp 里引用 SyncEngine 的段亦同闸。
# davsource 无 Q_OBJECT 不需 moc；syncprogressdialog 有 Q_OBJECT，由 qmake moc。
# bundledpackspage（表情包目录）依赖 stickerstore，confirmpopup（卸载确认）
# 只被它使用 → 二者搭同一道 Qt3/Qt≥5 闸；mainwindow.cpp 的注册、
# stickerlistpage.cpp 的菜单开页用 #if defined(QT3_BUILD)||QT_VERSION>=0x050000 同闸。
isEmpty(QT_VERSION) {
    SOURCES += src/davsource.cpp src/syncprogressdialog.cpp src/stickerstore.cpp \
        src/bundledpackspage.cpp src/confirmpopup.cpp \
        src/phoneqpage.cpp src/ipinfopage.cpp
    HEADERS += src/davsource.h src/syncprogressdialog.h src/stickerstore.h \
        src/bundledpackspage.h src/confirmpopup.h \
        src/phoneqpage.h src/ipinfopage.h
} else:!lessThan(QT_VERSION, 5.0.0) {
    SOURCES += src/davsource.cpp src/syncprogressdialog.cpp src/stickerstore.cpp \
        src/bundledpackspage.cpp src/confirmpopup.cpp \
        src/phoneqpage.cpp src/ipinfopage.cpp
    HEADERS += src/davsource.h src/syncprogressdialog.h src/stickerstore.h \
        src/bundledpackspage.h src/confirmpopup.h \
        src/phoneqpage.h src/ipinfopage.h
    # stickerstore.cpp 的 Qt4+ 分支直接 include 原件 qnaturalsort.h（Qt3 走
    # stikcommon/qnaturalsort_shim.h）；列表页 pack 标题排序也用它。故补原件
    # 的搜索路径并编译其 .cpp（anystik 侧同样编此文件，见 CMakeLists:121）。
    INCLUDEPATH += $$PWD/../vendor/qwebdav
    SOURCES += $$PWD/../vendor/qwebdav/qnaturalsort.cpp
    HEADERS += $$PWD/../vendor/qwebdav/qnaturalsort.h
}

# src/main.cpp 与 src/mainwindow.cpp 都 #include "app_icon.xpm"（内嵌 XPM，
# 托盘/任务栏图标不依赖 exe 旁的外部文件），故把工程根目录加进搜索路径
INCLUDEPATH += \
    src \
    $$PWD \
    $$STIKCOMMON_INCLUDES

# 应用图标（macOS 用 icns；Windows 用 .rc；Linux 走内嵌 xpm）
QMAKE_ICON = app_icon.icns
RC_FILE = app_icon.rc

QMAKE_CXXFLAGS += $$STIKCOMMON_CFLAGS
QMAKE_CFLAGS   += $$STIKCOMMON_CFLAGS

# ══ Qt 版本探测（镜像 qltox.pro）：Qt3 qmake(1.07a) 无 QT_VERSION 变量 ══
!isEmpty(QT_VERSION) {
    message("qlstik: Building for Qt4+ - QT3_BUILD not defined")
} else {
    message("qlstik: Building for Qt3 - adding QT3_BUILD")
    DEFINES += QT3_BUILD
    # qlcomp 的 compat34.h / compatcore34.h 全部靠 QT3_BUILD 走 Qt3 小写头分支，
    # 所以这个宏必须在 include(qlite.pri) 之前可见（qlite.pri 自身用
    # isEmpty(QT_VERSION) 自判，与本宏无关，故顺序不影响它的托盘分支选择）。
    # *nix/bsd/mac/wsl
    QMAKE_EXE = $$system(ps -p $PPID -o args= | head -1 | awk '{print $1}')
    QTDIR_AUTO = $$system(dirname $(dirname $$QMAKE_EXE))
    isEmpty(QTDIR) {
        message("Auto QTDIR ... $$QTDIR_AUTO")
        QTDIR = $$QTDIR_AUTO
        INCLUDEPATH += $$QTDIR/include
        QMAKE_INCDIR_QT    = $$QTDIR/include
        QMAKE_LIBDIR_QT    = $$QTDIR/lib
        QMAKE_MOC          = $$QTDIR/bin/moc
        QMAKE_UIC          = $$QTDIR/bin/uic
        QMAKE_QMAKE        = $$QMAKE_EXE
        QMAKE              = $$QMAKE_EXE
        QMAKE_LRELEASE     = $$QTDIR/bin/lrelease
    }
}

# ══ C++ 底线：Qt3 = c++14；Qt4/5 = c++14；Qt6 = c++17 ══
# Qt4 从 c++11 提到 c++14：批次 1 的 libobfuscate（davobfus）用 relaxed constexpr，
# c++11 下编不过。qmake 3.x 不支持按文件 CXXFLAGS，只能全局提；qlcomp 在 c++14
# 下实测无回归（build-qt4 全绿）。
# C 源一律 gnu 模式（不能用 -std=c11/c17）：myvendor/netut/ipaddr_list.c 依赖
# getnameinfo / NI_MAXHOST / IFF_UP，这些在 __STRICT_ANSI__ 下不声明；
# anystik 侧 CMake 也是 gcc 默认 gnu 模式编它，保持行为一致。
QMAKE_CXXFLAGS += -O0
QMAKE_CFLAGS   += -O0
# sha1.c（Steve Reid）在未定义 SHA1HANDSOFF 时，SHA1_Transform 会把 const 输入
# 缓冲区强转后**就地改写**（blk0 字节序交换 + blk 消息扩展写回），粘贴经
# qPasteSha1Hex 后 1.6MB JPEG 字节被毁 → 落盘损坏、libjpeg 报 Corrupt JPEG。
# 编译期打开 hands-off 分支（先拷贝 workspace 再算），不改库源码；
# 上游注释见 sha1.c:89「Copies data before messing with it」。摘要/ID 不变。
DEFINES += SHA1HANDSOFF
!isEmpty(QT_VERSION) {
    # sha1 实现：Qt3 侧已由 stikcommon.pri 引入 $STIKCOMMON_DIR/sha1.c（仅 Qt3
    # 编译，见 stikcommon.pri:433），Qt4+ 需补 qlcomp/sha1.c（同 Steve Reid 实现）。
    SOURCES += ../qlcomp/sha1.c
    greaterThan(QT_VERSION, 5.0.0) {
        QMAKE_CXXFLAGS += -std=c++17
        QMAKE_CFLAGS   += -std=gnu17
    } else {
        QMAKE_CXXFLAGS += -std=c++14
        QMAKE_CFLAGS   += -std=gnu11
    }
} else {
    QMAKE_CXXFLAGS += -std=c++14
    QMAKE_CFLAGS   += -std=gnu11
}
QMAKE_CXXFLAGS += -fstack-protector-strong
QMAKE_CFLAGS   += -fstack-protector-strong

# asan double memory usage!!!
contains(CONFIG, asan) {
    QMAKE_CXXFLAGS += -fsanitize=address
    QMAKE_CFLAGS   += -fsanitize=address
    QMAKE_LFLAGS   += -fsanitize=address
}

!win32: QMAKE_LFLAGS += -rdynamic

# ══ 依赖检测（镜像 qltox.pro）══
# FreeType2（qlcomp 的 emoji 渲染）
FREETYPE_LIBS = $$system(pkg-config --libs freetype2 2>/dev/null)
!isEmpty(FREETYPE_LIBS) {
    QMAKE_CXXFLAGS += $$system(pkg-config --cflags freetype2 2>/dev/null)
    LIBS += -lcurl -ldl $$FREETYPE_LIBS
    message("FreeType2: detected via pkg-config")
} else {
    INCLUDEPATH += /usr/include/freetype2
    LIBS += -lcurl -lfreetype -ldl
    message("FreeType2: pkg-config not found, using fallback paths")
}

# libcurl：EventPoller 的 curl_multi 后端（需 >= 7.66 才有 curl_multi_poll）
LIBS += -lcurl

# SQLite（StickerStore / qltox 系 *_db；批次 5 起为必需，批次 0a 先按可选探测）
SQLITE_CFLAGS = $$system(pkg-config --cflags sqlite3 2>/dev/null)
SQLITE_LIBS   = $$system(pkg-config --libs sqlite3 2>/dev/null)
!isEmpty(SQLITE_LIBS) {
    INCLUDEPATH += $$SQLITE_CFLAGS
    LIBS += $$SQLITE_LIBS
    DEFINES += HAVE_SQLITE
    message("SQLite: $$SQLITE_LIBS")
} else {
    message("SQLite: not found via pkg-config (批次 5 StickerStore 之前不影响构建)")
}

# libheif (AVIF/HEIF image codec) — 复用 qlappcom/avif_cache（qltox 同源）
# 支持系统 pkg-config (/usr) 与 /opt/vcpkg/installed；缺失则阻塞。
VCPKG_INSTALLED_DIR = $$(VCPKG_INSTALLED_DIR)
isEmpty(VCPKG_INSTALLED_DIR): VCPKG_INSTALLED_DIR = /opt/vcpkg/installed
VCPKG_TRIPLET = $$(VCPKG_TRIPLET)
isEmpty(VCPKG_TRIPLET) {
    macx: VCPKG_TRIPLET = x64-osx-dynamic
    else: VCPKG_TRIPLET = x64-linux-dynamic
}
VCPKG_LIBHEIF_PC = $$VCPKG_INSTALLED_DIR/$$VCPKG_TRIPLET/lib/pkgconfig

LIBHEIF_LIBS = $$system(pkg-config --libs libheif 2>/dev/null)
LIBHEIF_CFLAGS = $$system(pkg-config --cflags libheif 2>/dev/null)
LIBHEIF_I = $$system(pkg-config --cflags-only-I libheif 2>/dev/null | sed 's/-I//g')
isEmpty(LIBHEIF_LIBS) {
    exists($$VCPKG_LIBHEIF_PC/libheif.pc) {
        LIBHEIF_CFLAGS = $$system(PKG_CONFIG_PATH=$$VCPKG_LIBHEIF_PC pkg-config --cflags libheif 2>/dev/null)
        LIBHEIF_LIBS = $$system(PKG_CONFIG_PATH=$$VCPKG_LIBHEIF_PC pkg-config --libs libheif 2>/dev/null)
        LIBHEIF_I = $$system(PKG_CONFIG_PATH=$$VCPKG_LIBHEIF_PC pkg-config --cflags-only-I libheif 2>/dev/null | sed 's/-I//g')
    }
}
isEmpty(LIBHEIF_LIBS) {
    error("libheif not found (required for AVIF/HEIF). Install libheif dev or provide vcpkg ($$VCPKG_LIBHEIF_PC)")
}
QMAKE_CXXFLAGS += $$LIBHEIF_CFLAGS
INCLUDEPATH += $$LIBHEIF_I
LIBS += $$LIBHEIF_LIBS
DEFINES += HAVE_LIBHEIF
message("libheif: $$LIBHEIF_LIBS")

# TIFF（libtiff，系统库）：Qt3 无 tiff 插件，qimagereader_shim 垫片经 libtiff 解
# .tif。探测到则 DEFINES=HAVE_LIBTIFF 并链 -ltiff；探测不到维持现状（tiff 被上层
# 白名单明确拒绝），构建不失败。镜像上面 sqlite 的 pkg-config 探测写法。
# 不加 --cflags：libtiff-4 的 cflags 仅是 -I/usr/include/webp（头依赖），文件只
# include <tiffio.h>，/usr/include 默认可达。
TIFF_LIBS = $$system(pkg-config --libs libtiff-4 2>/dev/null)
!isEmpty(TIFF_LIBS) {
    LIBS += $$TIFF_LIBS
    DEFINES += HAVE_LIBTIFF
    message("TIFF: $$TIFF_LIBS -> HAVE_LIBTIFF")
} else {
    message("TIFF: libtiff-4 not found; tiff stays unsupported")
}

# zlib（批次 3 起 zipu 解压用；先挂上，后续批次不必再动 .pro）
LIBS += -lz

# OpenSSL：批次 3c-1 的 qsslprobe 走裸 socket + SSL_connect 取真实证书（Qt3 的
# QSslSocket 缺 QSslConfiguration/自定义 CA 装载能力），qcabundle 也要用
# X509 解析，故需显式链 libssl/libcrypto。--as-needed 下传递依赖不算数，必须显式。
LIBS += -lssl -lcrypto

# hjson（qlcomp 的 hjson_wrap.cpp / jsonview 需要；与 qltox 同一份 vcpkg 产物）
# webp：macOS 无系统 libwebp 及其头文件，故与 hjson 同树 x64-osx-dynamic 取 -I/-L；
#       stikcommon.pri 的 -lwebpmux -lwebp 由这里的路径解析。Linux 走系统 libwebp/头
#       文件，webp 的 vcpkg 路径只在 macx 分支需要。
macx {
    INCLUDEPATH += /opt/vcpkg/installed/x64-osx-dynamic/include
    LIBS += -L/opt/vcpkg/installed/x64-osx-dynamic/lib -Wl,-rpath,/opt/vcpkg/installed/x64-osx-dynamic/lib -lhjson -lwebpmux -lwebp
} else {
    INCLUDEPATH += /opt/vcpkg/installed/x64-linux-dynamic/include
    LIBS += -L/opt/vcpkg/installed/x64-linux-dynamic/lib -Wl,-rpath,/opt/vcpkg/installed/x64-linux-dynamic/lib -lhjson
}

# X11：qlite.pri 已带 -lXss -lX11；这里显式补 -lX11（--as-needed 下传递依赖不算）
unix:!macx: LIBS += -lX11

# dlopen/dlsym/dlclose（qlcomp 插件与 emoji 字体加载）
LIBS += -ldl

# Emoji rendering with FreeType（color emoji fonts）
DEFINES += EMOJI_RENDER_QT34

# 安装
target.path = /usr/local/bin
INSTALLS += target
