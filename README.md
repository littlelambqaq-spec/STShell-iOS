# STShell (iOS 酒馆壳)

基于柏宝阁，专为 SillyTavern 打造的原生 SwiftUI iOS 套壳工具，支持 **SideStore 免费自签**，无需 Mac 即可通过 GitHub Actions 云端打包 `.ipa`。

## 核心功能
- **原生 WKWebView**：全屏加载酒馆，完整支持删除确认/重命名弹窗、角色卡/JSON 导入与导出（拦截 Blob 下载直接呼出系统分享菜单）。
- **后台静音保活**：通过 `AVAudioSession (.playback + .mixWithOthers)` 在后台播放极低音量的静音轨道，切后台或锁屏时流式回复不断联，且**不会打断其他音乐 App 播放**。
- **多服务器切换**：内置可拖动半透明悬浮球，随时新增/切换局域网、穿透或反代地址。
- **屏幕常亮**：可选开启防熄屏。

## 零 Mac 云端打包步骤
1. 在 GitHub 新建一个仓库（Public 或 Private 均可）。
2. 将本压缩包解压后的所有文件（包含 `.github` 文件夹）上传到仓库根目录。
3. 进入仓库顶部的 **Actions** 页面，等待自动运行完成（或手动点击 `Run workflow`）。
4. 运行变绿后，点进该次记录，在底部 **Artifacts** 下载 `STShell-iOS-IPA`，解压即可得到 `STShell-iOS.ipa`。
5. 将 `.ipa` 传到 iPhone，在 **SideStore** 中导入安装。
