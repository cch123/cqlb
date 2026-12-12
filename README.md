# cqlb (超强两笔)

macOS 标准输入法版本的超强两笔。最多四键上屏，重码少，基于
`InputMethodKit` 接入系统输入源。

**下载安装：<https://cch123.github.io/cqlb/>**

## 功能特性

**输入**
- 两种编码方案：超强两笔、超强音形，在设置里切换，立即生效
- 最多四键上屏
- 自动四码上屏
- 支持临时拼音输入（编码前加 `i`）
- 支持临时英文输入
- Emoji 联想输入

**界面**
- 内嵌预编辑，编码直接显示在当前文本框内
- 横排/竖排候选窗口，跟随光标显示
- 浅色/深色/跟随系统外观
- 候选词数量、字体、字号均可配置
- 输入法菜单内置设置窗口，不需要额外安装设置 App

**辅助**
- 反查编码/拼音显示
- 离线英文释义（默认关闭），选词仍上屏中文
- 临时英文支持离线中文释义（默认关闭），选词和回车仍输入英文
- GB2312 字符过滤（默认关闭）
- 由 macOS 按需加载，无需辅助功能权限或登录项

## 系统要求

- macOS 14.0 (Sonoma) 或更高版本
- 构建需要 Swift 工具链（Xcode 15+ 或对应版本 Swift toolchain）
- 分发需要 Apple Developer ID Application 证书和公证凭证

## 快速开始

```bash
git clone https://github.com/cch123/cqlb.git && cd cqlb
```

```bash
# 1. 在 Makefile 里把 IME_CERT_NAME 改成你自己的 Developer ID
#    "Developer ID Application: Your Name (TEAMID)"

# 2. 首次配置公证凭证（一次性）：
xcrun notarytool store-credentials cqlb-notary \
    --apple-id "your@apple-id" \
    --team-id "YOURTEAMID" \
    --password "xxxx-xxxx-xxxx-xxxx"

# 3. 本机安装调试版 IME
make install

# 4. 生成可分发 release zip
make package-ime

# 5. 用同一份已公证的输入法生成签名并公证的磁盘映像
make dmg-ime

# 6. 生成 macOS 安装包 pkg（安装到 /Library/Input Methods）
make pkg-ime
```

`make package-ime` 会执行 release 构建、Developer ID 签名、提交 Apple
公证、staple、验证，并生成：

```
dist/cqlb-ime-notarized.zip
```

`make dmg-ime` 会为 `dist/cqlb-ime-notarized.dmg` 单独签名、公证并附上票据。
打开磁盘映像，将 `cqlb-ime.app` 拖入其中的 `Input Methods` 文件夹快捷方式，
按提示授权。推出磁盘映像后，注销并重新登录。

`make pkg-ime` 会把 `dist/cqlb-ime.app` 里当前已公证并 staple 的 IME
打成安装包：

```
dist/cqlb-ime-installer.pkg
```

pkg 组件被标记为不可重定位，会固定安装到 `/Library/Input Methods`。
安装脚本会清理当前登录用户下旧的
`~/Library/Input Methods/cqlb-ime.app`，避免同一个 bundle identifier
同时存在两份时系统拉起旧副本。

默认会生成未签名 pkg。它内部的 `cqlb-ime.app` 已签名并公证，但 pkg
本身要完全无警告分发还需要 Developer ID Installer 证书：

```bash
make pkg-ime PKG_CERT_NAME="Developer ID Installer: Your Name (TEAMID)"
```

首次安装后，到 **系统设置 → 键盘 → 文本输入 → 输入法 → +** 添加
“超强两笔”。

## 快捷键

| 快捷键 | 功能 |
|--------|------|
| `Option` + `Space` | 切换中/英文模式（可在设置中改为 `Shift` + `Space` 或关闭） |
| `Shift` 单击 | 快速切换中/英（<300ms，中间不按其他键或鼠标；可限定左/右 Shift 或关闭） |
| `i` + 拼音 | 临时拼音反查 |
| `'` + 英文 | 临时英文输入（空格连词，`Enter` 上屏）；超强音形方案下引导键是 `;` |
| 数字键 `1`-`9` / 鼠标点击 | 选择对应候选词 |
| `Space` | 上屏高亮候选词，临时英文中插入空格 |
| `Enter` | 上屏原始输入 |
| `↑` `↓` `←` `→` | 移动高亮 |
| `Tab` | 临时英文中补全高亮单词，中文和拼音候选中移到下一项 |
| `-` `=` / `PageUp` `PageDown` | 翻页 |
| `Escape` | 清空当前输入 |

## 工作原理

1. **IMKServer 启动** — 系统 `TextInputMenuAgent` 按需拉起 IME 进程
2. **事件处理** — `IMKInputController.handle(_:client:)` 接收 NSEvent
3. **编码匹配** — 击键送入引擎，查询超强两笔码表，匹配候选词
4. **内嵌预编辑** — `client.setMarkedText` 把编码显示在文本框内
5. **文本上屏** — `client.insertText` 提交最终文本
6. **候选窗口** — 通过 IMK client API 获取光标位置并绘制候选窗口

## 配置

菜单栏输入法图标 → **超强两笔 → 设置…**

设置窗口在 `cqlb-ime.app` 进程内打开，读写：

```
~/Library/Application Support/cqlb/config.json
```

可配置项：

| 类别 | 选项 |
|------|------|
| 外观 | 字体、字号、候选词数量、横排/竖排、光效、是否显示编码行、配色方案、强调色 |
| 功能 | 编码方案（超强两笔 / 超强音形）、Emoji 联想、GB2312 过滤、临时英文、临时拼音、候选注释（编码/拼音）、英文释义、中文释义 |
| 键位 | 两种方案的键位图和取码规则（只读） |
| 快捷键 | 中英切换键、Shift 单击切换 |

### 英文释义

在 **设置 → 功能 → 候选词 → 英文释义** 打开开关，在 **外观** 页可以预览效果。
两笔和音形输入 `pbg`，首选「苹果」旁会显示 `apple`。按空格、数字 `1` 或点击
`apple` 都只上屏「苹果」。继续输入到 `pbgg` 仍会自动上屏。

英文释义和编码、拼音注释可以单独开关。横排空间不足时，英文会移到中文下方。
竖排时英文优先对齐成一列。拼音反查（如 `ipingguo`）也支持释义。
临时英文补全、Emoji 建议和网址输入沿用原有行为。

输入法只在本机按当前页的完整候选词查找短释义，不联网。部分缺词由 Codex
预先补译，打字时不调用模型。生僻字和含义不确定的词可能留空。多义词只显示
一个释义，不根据上下文切换，部分译法可能不准确。配置项为
`functions.showEnglishGloss`，默认值为 `false`。

### 临时英文的中文释义

开启 **设置 → 功能 → 输入辅助 → 临时英文** 后，在 **候选词** 里打开 **中文释义**。
外观页可切换到「临时英文」预览。两笔输入 `'apple`，音形输入 `;apple`，
候选会显示「apple 苹果」。输入到 `app` 时，也能看到「apply 申请」和「apple 苹果」。

用方向键选中 `apple`，按 `Tab` 补全，再按回车上屏 `apple`。跳过 `Tab` 直接回车
会保留原来输入的 `app`。补全后会自动留一个空格，可以直接输入下一个单词。
数字键或鼠标点击候选也能补全。关闭中文释义后仍可用 `Tab` 补全。

配置项 `functions.showChineseGloss` 默认值为 `false`，可与英文释义独立开关。
只离线查当前页的英文候选，每个词显示一个短释义。多义词不区分上下文，
缺词和难以确定的缩写不显示提示。候选顺序、数字键和上屏内容都不受释义影响。

### 用户词库

菜单栏输入法图标 → **编辑用户词库…**（或设置 → 功能 → 打开词库文件），编辑：

```
~/Library/Application Support/cqlb/user.dict.yaml
```

超强音形的词库是同目录下的 `user.cqyx.dict.yaml`，两个方案互不影响。

每行一个词条，字段用 Tab 分隔，保存后立即生效：

```
词组<Tab>编码          与原词库重码时排在后面
词组<Tab>编码<Tab>2    与原词库重码时排在前面
词组                  不写编码：按构词规则自动编码
```

自动编码规则与 Rime 方案一致：二字词取每字前两码，三字词取首字前两码
加后两字首码，四字及以上取第一、二、三、末字首码。

## 项目结构

```
cqlb/
├── Sources/
│   ├── CqlbCore/         # 核心库：引擎、码表、配置
│   ├── CqlbCandidateUI/  # 输入法和设置预览共用的候选面板
│   ├── CqlbIME/          # IME：IMKServer、IMKInputController、候选窗口
│   ├── CqlbSettingsUI/   # 输入法内置 SwiftUI 设置界面
│   ├── CqlbSettingsPreview/ # 单独运行设置窗口的开发工具
│   ├── CqlbQuery/        # 命令行查询工具（开发用）
│   └── CqlbRepl/         # 交互式 REPL（开发用）
├── Dicts/                # 码表文件
├── Resources/            # IME Info.plist、本地化、图标
├── scripts/              # 图标、中英文释义词库和安装包脚本
├── Package.swift
├── Makefile
└── dev.sh
```

## 构建命令

```bash
make build                 # debug 构建 cqlb-ime
make install               # debug 构建并安装到 ~/Library/Input Methods
make install CONFIG=release
make package-ime           # release + notarize + zip，不写入 ~/Library
make dmg-ime               # 为已公证的输入法制作签名并公证的 DMG
make pkg-ime               # 从 dist 中已公证的 IME 生成 pkg 安装包
make package-installer     # release + notarize + zip + pkg
make test                  # 运行引擎和候选面板测试
make preview               # 单独打开设置窗口（调设置界面用，不必重装输入法）
.build/debug/cqlb-ime --preview-candidates vertical dark   # 单独显示候选窗（调样式用）
.build/debug/cqlb-ime --preview-candidates gloss           # 显示英文释义，可加 pinyin 或 vertical
.build/debug/cqlb-ime --preview-candidates english         # 临时英文和中文释义，可加 vertical
make clean
make uninstall             # 删除 ~/Library/Input Methods/cqlb-ime.app
```

码表文件位于 `Dicts/`，构建时会自动复制到
`cqlb-ime.app/Contents/Resources/Dicts/`。

### 更新英文释义词库

仓库已包含生成好的 `Dicts/english_gloss.tsv`，日常构建无需下载。
更新时从 [MDBG](https://www.mdbg.net/chinese/dictionary?page=cc-cedict)
下载 CC-CEDICT 的 UTF-8 文本版，解压后在项目根目录执行

```bash
python3 scripts/build-english-glossary.py /path/to/cedict_ts.u8 --coverage
make test
```

脚本先筛选 CC-CEDICT 中的短释义并合并简繁词头，然后合并两个本地词表。

- `scripts/english-gloss-supplement.tsv` 是根据两笔、音形和拼音反查内置码表
  去重后由 Codex 补译的词表，只填补原词典空缺。无法确认的生僻字保留空白。
  每个词头只显示一个短释义，遇到多义词时可能不符合当前语境。重新构建无需调用模型。
- `scripts/english-gloss-overrides.tsv` 中的人工修订优先级最高。每行用 Tab
  分隔中文和英文，只有中文的行会移除该词的释义。修正译法时请编辑此文件。

生成文件按词头的 UTF-8 字节顺序排列，供输入法直接二分查找。
`--coverage` 可选，按三套内置码表各自的纯中文词头统计覆盖率，同时列出合并去重后
单字和多字词的缺词数。统计不读取个人词库或输入记录。

### 更新临时英文的中文释义词库

仓库已包含 `Dicts/chinese_gloss.tsv`。重新生成时，从
[ECDICT](https://github.com/skywind3000/ECDICT/tree/39cfb9672c0906b63569e0453c2e6abfb9ab182a)
取同一版本的 `ecdict.csv` 和 `LICENSE`，放在同一目录，再执行

```bash
python3 scripts/build-chinese-glossary.py /path/to/ECDICT/ecdict.csv
make test
```

脚本只收录 `Dicts/english.dict.yaml` 里的候选词，筛选短释义，并用词典明确给出的
原形关系补缺。`scripts/chinese-gloss-overrides.tsv` 中的修订优先，每行用 Tab
分隔英文和中文。查词时先匹配原始大小写，再尝试小写，便于区分 `US` 和 `us`。
两份释义文件都按 UTF-8 字节顺序排列，运行时映射文件并二分查找。

## IME 分发要点

### Bundle Identifier 必须含 `.inputmethod.` 作为中间组件

- ✅ `com.cqlb.inputmethod.cqlb`
- ✅ `im.rime.inputmethod.Squirrel`
- ✅ `com.apple.inputmethod.SCIM`
- ❌ `com.cqlb.inputmethod`

macOS IME 发现路径会过滤不符合 `.inputmethod.<suffix>` 形态的 bundle。

### 必须 Developer ID 签名 + 公证 + staple

macOS 15+ 上，第三方 IME 需要完整的 Developer ID 签名、公证和 stapled
ticket。Makefile 会在 `bundle-ime` 阶段做签名校验，在 `notarize-ime`
阶段做：

```bash
xcrun stapler validate dist/cqlb-ime.app
codesign --verify --strict -R="notarized" dist/cqlb-ime.app
```

### 名字本地化必须把 TISInputSourceID 作为 key

`Resources/zh-Hans.lproj/InfoPlist.strings` 里除了 `CFBundleName`，还必须
映射 mode ID：

```
"CFBundleName"                       = "超强两笔";
"com.cqlb.inputmethod.cqlb"          = "超强两笔";
"com.cqlb.inputmethod.cqlb.Hans"     = "超强两笔";
```

否则输入法列表里可能直接显示原始 identifier。

### Info.plist 必要键

- `LSBackgroundOnly=false` + `LSUIElement=true`
- `Contents/PkgInfo` 文件（8 字节 `APPL????`）
- `ComponentInputModeDict`
- `InputMethodConnectionName = $(PRODUCT_BUNDLE_IDENTIFIER)_Connection`

完整对照见 `Resources/IME-Info.plist`。

### pkg 必须禁用 bundle relocation

macOS Installer 默认会尝试按 bundle identifier 查找旧 app 并重定位安装目标。
输入法不能接受这个行为：如果 `cqlb-ime.app` 被重定位到构建目录或下载目录，
`TextInputMenuAgent` 可能注册错误路径，表现为切到输入法后按键没有反应。

`scripts/pkg-components.plist` 将 `BundleIsRelocatable` 设为 `false`，
`make pkg-ime` 必须带上这个 component plist。

### IME 菜单 / Fn HUD 图标用 Apple-style TIFF

输入法列表、菜单栏切换器和 Fn HUD 都走 TIS 小图标路径。当前使用
`cqlb-label.tiff`，不设置 `TISIconIsTemplate`，避免浅底深字被系统压成
单色 mask 后在选中态消失。

修改图标时需要 bump `CFBundleVersion`，并重启
`TextInputMenuAgent` / `TextInputSwitcher` / `ControlCenter` /
`SystemUIServer`，否则系统可能继续使用旧缓存。

### 首次公证可能要更久

新 Developer Team 的第一次公证可能进入 Apple 的 in-depth analysis 队列。
之后同一 Team ID 的提交通常几分钟完成。

## 已知限制

- 需要 Apple Developer ID（$99/年）做签名和公证。
- 光标定位依赖 client 实现；少数 Carbon/Terminal 应用不提供完整 IMK
  caret rect，候选窗口会回退到屏幕中下方。

## 致谢

- **付东升** — 超强两笔编码方案及码表
- **Rime** — 码表格式参考
- **OpenCC** — Emoji 数据
- **[CC-CEDICT](https://cc-cedict.org/wiki/) 贡献者和编辑** — 英文释义数据，由 MDBG 发布
- **[ECDICT](https://github.com/skywind3000/ECDICT)** — 临时英文的中文释义数据

## 许可证

项目代码采用 MIT 许可证。

`Dicts/english_gloss.tsv` 基于 CC-CEDICT 节选、整理和补充，与
`scripts/english-gloss-supplement.tsv` 和 `scripts/english-gloss-overrides.tsv` 一同采用
[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) 许可证。
原始数据的版本、来源、署名和校验值见生成文件开头。

`Dicts/chinese_gloss.tsv` 基于 ECDICT 节选和校订。原始数据采用
[MIT 许可证](https://github.com/skywind3000/ECDICT/blob/39cfb9672c0906b63569e0453c2e6abfb9ab182a/LICENSE)，
版权声明和许可全文保留在该文件开头。
