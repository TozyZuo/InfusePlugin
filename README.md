# InfusePlugin

为 Infuse 修复部分蓝光 ISO 播放时缺少音轨和字幕的问题。

当正片片段出现片头未包含的音轨或字幕时，插件会更新播放菜单，让新增轨道可以选择。插件不修改 ISO，也不提高默认探测上限。

## 兼容性

| 安装方式 | 测试结果 |
| --- | --- |
| Rootless 越狱（Dopamine） | 已通过 |
| LiveContainer | 已通过 |

已验证 Infuse 8.2.4 可以在进入正片后切换国语音轨、显示 PGS 字幕，并在跳转后继续播放。插件使用 Infuse 的内部方法，其他 Infuse 版本尚未验证。

## 安装

从 [GitHub Releases](https://github.com/TozyZuo/InfusePlugin/releases/latest) 下载对应文件。

### Rootless 越狱

1. 安装 `com.tozy.infuseplugin_*_iphoneos-arm64.deb`，或在包管理器添加 [越狱源](https://tozyzuo.github.io/cydia/) 后搜索 **Infuse Plugin**。
2. 完全退出并重新打开 Infuse。

如果已安装旧的 **Infuse Track Diagnostics** 测试版，请先卸载。

### LiveContainer

1. 将 `InfusePlugin.dylib` 导入 Infuse 的 **Tweak Folder** 并启用。
2. 重新启动 Infuse。插件识别的 Bundle ID 为 `com.firecore.infuse`。

## 从源码构建

需要 Xcode 和 iPhoneOS SDK。

```sh
./build.sh
```

DEB 和动态库会输出到 `dist/`。排查加载或轨道识别问题时，可以查看 Infuse 容器临时目录下的 `InfusePlugin.log`。
