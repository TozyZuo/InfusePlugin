# InfusePlugin

Infuse 蓝光 ISO 播放插件。播放过程中遇到尚未登记的音轨或字幕流时，调用 Infuse 的轨道构建方法更新列表。保留默认探测大小和原盘文件。

已在 iPhone 14 Pro Max、iOS 17、Infuse 8.2.4 上实测。测试盘从片头进入正片后可以切换国语、启用 PGS 字幕并跳转播放。插件使用 Infuse 的内部方法，其他版本的兼容性需要实测。

## 安装

- **Dopamine rootless**：安装 `com.tozy.infuseplugin_1.0_iphoneos-arm64.deb`。如果安装过开发测试版 Infuse Track Diagnostics，先卸载测试版，再安装正式版。完全退出并重新打开 Infuse。
- **LiveContainer**：将 `InfusePlugin.dylib` 导入 Infuse 对应的 Tweak Folder，启用该文件夹后重启 Infuse。插件识别原始 Bundle ID `com.firecore.infuse`。此加载方式尚未实机验证。

版本发布包含 DEB 和独立动态库。越狱源为 <https://tozyzuo.github.io/cydia/>。

## 构建

在装有 Xcode 和 iPhoneOS SDK 的 Mac 运行 `./build.sh`，产物位于 `dist/`。插件诊断日志位于 Infuse 容器临时目录中的 `InfusePlugin.log`。
