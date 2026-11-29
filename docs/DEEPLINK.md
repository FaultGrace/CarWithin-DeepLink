# 深链启动：carwithin://（快捷指令 / NFC 自动化用）

CarWithin 原来只能手动点「启动本机 CarPlay」。这个分支加了一组外部链接，让「快捷指令」能把
「打开 CarPlay → 选九号仪表 → 连仪表」串成一步，配合 NFC 标签或「靠近车辆」自动化，上车前一贴就启动。

> 注意：链接只能让 CarWithin 自己动手，**不能**替你在九号出行 App 里点导航，也不能唤醒仪表进入
> 投屏接收态（那一步仍由九号出行 App 的导航会话决定，见 issue #12）。本分支给的是
> 「先等一会儿，仪表进了投屏就自动接上」的等待窗口。

## 支持的链接

| 链接 | 作用 |
| --- | --- |
| `carwithin://start?target=192.168.1.1&retry=180` | 切到九号 5 寸输出、填好仪表 IP、以「本机 CarPlay」启动；窗口内连不上会一直重连 |
| `carwithin://start?target=192.168.1.1&retry=180&open=ninebot&wait=5` | 同上，启动完 CarPlay 后等 5 秒自动把九号出行拉到前台——**一条链接走完，你只需点「仪表投屏导航」** |
| `carwithin://start?target=192.168.1.1&retry=180&output=ninebot7` | 同上，换成九号 7 寸（`ninebot43` = 4.3 寸） |
| `carwithin://stop` | 停止当前投屏 |

参数：

- `target`：仪表 IP，省略时用 App 里保存的地址（九号 5 寸默认 `192.168.1.1`，4.3 寸默认 `192.168.169.1`）。
- `retry`：等待窗口秒数，0–900，默认 0（= 原来的行为：连不上就报错）。窗口内每秒发心跳，
  每 5 秒重建一次 UDP socket；收到仪表回应后正常出画。
- `output`：`ninebot`（默认）、`ninebot7`、`ninebot43`。
- `open`：启动 CarPlay 之后自动切过去的 App scheme，例如 `ninebot`（可用 `ninebotv6china`、
  `ninebotsegway1832` 备选）；不填则不切。
- `wait`：切过去之前等几秒，0–30，默认 5。**别设太小**，CarPlay 会话起来要 3–5 秒。

## 在快捷指令里怎么用

1. 打开「快捷指令」→ 自动化 → 新建个人自动化 → **NFC** → 贴上你的标签。
2. 动作 1：「打开 URL」→ `carwithin://start?target=192.168.1.1&retry=180`
   （先把 CarWithin 叫起来、切到九号 5 寸、**自动按「启动本机 CarPlay」**并开始等仪表）
3. 动作 2：「等待」→ 5 秒（等 CarPlay 会话真的起来，状态会变成「正在连接九号仪表…」）
4. 动作 3：把九号出行拉到前台，二选一：
   - 「打开 URL」→ `ninebot://`（若这个 scheme 在你的版本上无效，依次试 `ninebotv6china://`、`ninebotsegway1832://`）
   - 或直接用「打开 App」动作 → 选「九号出行」（**不依赖 scheme，永远可用**）
5. 关闭「运行前询问」，这样贴一下标签就直接执行。

**顺序必须是「先 CarWithin，后九号出行」**：CarWithin 一起来就在 `retry` 窗口里发心跳等仪表；
随后你在九号出行里点「仪表投屏导航」，仪表一进入投屏接收态，CarWithin 就会立刻接上出画。
反过来先开九号出行也行，但那样你得等仪表已经进投屏才启动 CarWithin，容易错过、还得多点一次。

前提：执行自动化时手机必须已经连在仪表热点上（`DIRECT-…`），否则 CarWithin 会报
「未获得 Wi-Fi 地址。请连接正确的 Wi-Fi 后重试。」

## 编译与安装

源码不带 MFi 身份文件，云端编译时从官方未签名 IPA 里取：

```sh
# 1) 下载官方 IPA 并取出身份文件
curl -L -o base.ipa https://github.com/xmz28/CarWithin/releases/download/v1.0.6/CarWithin-1.0.6-unsigned.ipa
unzip -q base.ipa -d base
mkdir -p App/BundledIdentity
cp base/Payload/TDSCarKit.app/{certificate.p7b,leaf.cer,private.x963} App/BundledIdentity/

# 2) 生成工程并编译（不签名）
TDS_BUNDLE_IDENTIFIER=com.hanlinzhou.SameDeviceCarPlayPoC python3 Tools/generate_project.py
xcodebuild -project TDSCarKit.xcodeproj -scheme TDSCarKit -configuration Release \
  -sdk iphoneos CODE_SIGNING_ALLOWED=NO -derivedDataPath build/source

# 3) 打包
mkdir -p Payload && cp -R build/source/Build/Products/Release-iphoneos/TDSCarKit.app Payload/
zip -qry CarWithin-deeplink.ipa Payload
```

没有 Mac 就用仓库里的 GitHub Actions（`.github/workflows/build-unsigned.yml`）：
Actions → build-unsigned → Run workflow，跑完在 Artifacts 里下载 `CarWithin-deeplink-ipa`。

产物用 Sideloadly 重签安装即可（和官方 unsigned IPA 一样，7 天有效期，到期重签）。

## 已知限制

- 仪表必须先进入「投屏接收态」（官方 App 点导航触发）才会开接收 socket；本分支只负责等待和重连，
  不解决唤醒。Wi-Fi 侧抓包已确认没有唤醒报文，触发在手机 ↔ 车辆的蓝牙链路。
- 深链只在本 App 内生效，不改变 CarPlay 会话本身；iOS 27 上第三方 App 调起 `ninebot://` 是否成功，
  取决于九号出行 App 是否注册了公开 scheme（本分支按 `ninebot` / `ninebotv6china` / `ninebotsegway1832`
  三个候选测试中）。
- 编译产物没有代码签名，Sideloadly 重签后 App 的 entitlements 以 Sideloadly 为准；
  如果发现读不到 Wi-Fi 名称，`target` 参数直接写死 IP 即可，不影响投屏。
