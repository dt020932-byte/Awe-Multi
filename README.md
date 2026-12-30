<p align="center">
  <img src="docs/icon.png" alt="Awe" width="112" height="112">
</p>

<h1 align="center">Awe</h1>

[![Version](https://img.shields.io/github/v/release/huami1314/Awe?label=version&color=161823)](https://github.com/huami1314/Awe/releases/latest)
[![Platform](https://img.shields.io/badge/iOS-26%2B-161823?logo=apple)](#安装)
[![SwiftUI](https://img.shields.io/badge/Swift-SwiftUI-orange?logo=swift)](https://github.com/huami1314/Awe)
[![License](https://img.shields.io/badge/license-GPLv3-blue)](LICENSE)

第三方抖音客户端，适配 iPhone Duo 与普通 iPhone。

> **测试环境**：iPhone Duo、iPhone 18 Pro Max · iOS `27.2`

## 功能

- **视频流**：推荐、关注、同城、直播，左右滑切换，可排序、可隐藏；支持图文和实况照片。
- **弹幕倍速**：弹幕显示与发送，倍速、清晰度选档，长按加速可左右换挡、下滑锁定。
- **清屏**：双指放大进入清屏，返回桌面转为画中画。
- **听抖音**：将视频流或搜索结果当作歌单播放，跳过直播和图文，锁屏切换上下条，支持定时停止。
- **多账号**：进入「我 → 设置 → 账号」，点「添加账号」登录其他账号。每次使用一个账号，点头像或昵称切换。左滑可从本机移除其他账号，退出登录只影响当前账号。
- **互动**：评论、回复、表情、配图、@，点赞、收藏、火花，私信与互动消息，分享给好友可多选。需登录抖音。
- **折叠屏**：外屏、内屏、半折分别适配布局。

私信文字和图片发送失败后可点红色图标重试。分享给多人时，「重试」只发送给明确失败的联系人。看到「未确认」请先查看聊天记录，避免重复发送。视频已发出但留言失败时，只需单独补发文字。

## 安装

本地修改版需按下方编译步骤生成安装包。上游发布的安装包不包含这里的改动。

[Releases](https://github.com/huami1314/Awe/releases/latest) 下载 `Awe.ipa`，用自己的证书签名安装，需要 iOS 26 以上。有新版本时应用内会提醒。

## 编译

需要 Xcode 27.1 以上和 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。

```sh
brew install xcodegen
scripts/build-ipa.sh      # 产物是未签名的 build/Awe.ipa
```

## 账号与消息回归测试

安装 Swift 6.2 和 Node.js 18 或以上版本后，在项目根目录运行 `scripts/test-account-chat.sh`。测试使用本地数据和模拟网页，不会向任何人发送消息。

真机验收时可用两个自有账号互发。先登录 A，取消一次添加账号并确认仍为 A。再添加 B，重启后确认仍选中 B，切回 A 检查消息和联系人。用 A 向 B 发送相同文字两次、一张图片和一个带留言的视频，切回 B 核对数量和内容。最后退出 B，确认 A 仍可切换。

## 反馈

有问题或建议可以在 [Issues](https://github.com/huami1314/Awe/issues) 提出。

## 鸣谢

部分接口参考了 [DouDuo](https://github.com/81199000/DouDuo) 和 [douyin-tv](https://github.com/Amor5207/douyin-tv)。

## 免责

核心功能基于抖音 Web 端实现，抖音改版后可能出现功能失效、异常等情况，会视情况尽力维护。

使用第三方客户端存在相应风险，不排除账号被封禁、封控等情况。使用即视为同意自行承担全部风险，作者不负任何责任。

## 许可

[GPL-3.0](LICENSE)。与抖音、字节跳动无关，仅供学习研究。
