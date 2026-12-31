<p align="center">
  <img src="docs/icon.png" alt="Awe" width="112" height="112">
</p>

<h1 align="center">Awe Multi</h1>

[版本 1.2.0](CHANGELOG.md) · **iOS 26.0+** · [GPL-3.0-only](LICENSE)

Awe Multi 是基于 [huami1314/Awe](https://github.com/huami1314/Awe) 的第三方抖音 iOS 客户端修改版。本项目以[上游提交 `eadc9ee`](https://github.com/huami1314/Awe/commit/eadc9eee9bda6aecbfc197c23d5b0a00f19d6fb4)为基础，保留原有的视频浏览体验，增加多账号切换，并恢复私信发送和视频分享。

感谢原作者 **huami1314** 和 [Awe 的所有贡献者](https://github.com/huami1314/Awe/graphs/contributors)。原项目的版权声明及第三方署名见 [NOTICE](NOTICE)。

## 安装与更新

1. 登录有仓库访问权限的 GitHub 账号，打开 [Awe Multi Releases](https://github.com/dt020932-byte/Awe-Multi/releases/latest)。
2. 在发行页下载 IPA。安装包为未签名版本，需要签名后安装，设备需运行 **iOS 26.0 或以上**。
3. 将来更新时，从同一发行页下载新版。应用内可从「我 → 设置 → 查看版本发布」在浏览器中打开该页面。

请认准 **Awe Multi** 的发行页。上游 Awe 的安装包不含本项目的多账号和消息修改。各版变更见 [更新日志](CHANGELOG.md)。

## 本修改版的功能

### 多账号登录与切换

在「我 → 设置 → 账号」点「添加账号」，完成扫码或手机号登录。每次只使用一个账号，各账号分别保存登录状态。点账号列表中的头像或昵称即可切换，重启应用会回到上次选中的账号。

左滑其他账号可从本机移除。退出登录只影响当前账号。新增账号时取消登录，会继续使用原账号。

### 私信与视频分享

- 登录后可在聊天中发送文字或图片。明确失败的消息可点红色图标重试。若提示「未确认」，先查看聊天记录，避免重复发送。
- 在视频的分享菜单中选择联系人或群聊，可选多人并附上留言。发送给多人时，重试只会发给明确失败的对象。视频已送达但留言失败时，可在聊天中单独补发文字。

已在真机确认可添加多个账号和发送私信。图片、视频分享和异常回执另有离线测试，完整的真机回归步骤见下文。

## 继承自 Awe 的功能

- **浏览与播放**：推荐、关注、同城、直播、图文和实况照片，支持频道排序与隐藏。
- **视频交互**：弹幕、播放速度和清晰度调节、双指清屏、画中画，以及 iPhone Duo 的外屏、内屏和半折布局。
- **听抖音**：把视频流或搜索结果当作歌单播放，支持锁屏切换和定时停止。
- **互动**：评论、回复、表情、配图、@ 提及、点赞和收藏。涉及账号的操作需登录抖音。

## 从源码构建

需要 macOS、**Xcode 27.1 或以上**以及 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。发行构建使用 Xcode 27.2。

```sh
brew install xcodegen
./scripts/build-ipa.sh
```

在仓库根目录执行以上命令，产物为未签名的 `build/Awe.ipa`。若要构建特定发行版，请使用发行页附带的对应源码或检出该版本的 Git 标签。

## 测试与反馈

使用 Swift 6.2 或以上版本及 Node.js 18 或以上版本，运行 `./scripts/test-account-chat.sh`。测试使用本地数据和模拟网页，不会发送真实消息。

真机回归可用两个自有账号。登录 A 后取消一次添加账号，确认仍为 A。添加 B 并重启，确认仍选中 B。切回 A，给 B 发送相同文字两次、一张图片和一个带留言的视频，然后切回 B 核对数量和内容。最后退出 B，确认 A 仍可切换。

多账号、私信、分享或本修改版安装问题，请在 [Awe Multi Issues](https://github.com/dt020932-byte/Awe-Multi/issues) 反馈。可附上版本号、iOS 版本和复现步骤。发送截图和诊断日志前，请遮盖手机号、私信内容和登录凭据。

## 开源许可与鸣谢

- **Awe** 由 [huami1314](https://github.com/huami1314) 及上游贡献者开发。保留 `Copyright (C) 2026 huami1314`。
- **DouDuo**、**douyin-tv** 和 **province-city-china** 的来源、版权及各自许可详见 [NOTICE](NOTICE)。也感谢这些项目的作者和贡献者。

Awe Multi 沿用上游的 **GNU General Public License v3.0 only（GPL-3.0-only）**，详见 [LICENSE](LICENSE)。原版权、许可证全文及第三方声明随源码和应用保留。各发行版的对应源码可在本仓库按发行标签获取。

本项目是非官方客户端，与抖音及字节跳动无关联。抖音 Web 端的变化可能影响功能，使用第三方客户端存在账号受限风险。
