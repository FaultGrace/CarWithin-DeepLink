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

## 在快捷指令里怎么用（build 19 起：一条链接）

先记住这条链接：

```
carwithin://start?target=192.168.1.1&retry=180&open=ninebot&wait=5
```

它会：切到「九号 5 寸」→ 自动按「启动本机 CarPlay」→ 等 5 秒 → 自动跳到九号出行。
你唯一要手动做的，是在九号出行里点「仪表投屏导航」。

### 做法 A：NFC 贴纸（推荐，贴一下就跑）

1. 打开「快捷指令」App → 底部「自动化」→ 右上角「+」（iOS 17+ 是「新建自动化」）。
2. 选 **NFC** → 点「扫描」→ 把手机顶部靠近标签 → 给它起个名字（例如「上车」）→ 下一步。
3. 点「添加操作」→ 搜索框输入 `URL` → 选 **「打开 URL」** → 把上面那条链接粘进去。
4. 下一步 → 把 **「运行前询问」关掉**（iOS 17+ 叫 **「立即运行」打开**）。
5. 完成。以后贴一下标签就跑。

### 做法 B：连上仪表 Wi-Fi 自动跑（连贴都省了）

1. 「自动化」→「+」→ 选 **Wi-Fi** → 网络选 `DIRECT-9c4hXR6I2`（就是仪表热点）。
2. 同样加「打开 URL」动作，粘同一条链接。
3. 关掉「运行前询问」/打开「立即运行」→ 完成。
4. 手机一自动连上仪表热点，整条流程就开始了。

### 做法 C：手动图标（想自己控制时机）

在「快捷指令」里新建一条，只放「打开 URL」+ 这条链接，然后长按 → 添加到主屏幕；
上车点一下图标即可。

### 前提和常见坑

- **手机必须已经连在仪表热点上**，否则 CarWithin 会报「未获得 Wi-Fi 地址」。
- 「运行前询问」必须关，否则每次触发都会先弹一个「运行」确认。
- 如果 `open=ninebot` 没把九号出行拉起来：把 `wait=5` 调成 `wait=8`；
  仍然不行就把「打开 URL」动作换成 **「打开 App」→ 九号出行**（不依赖 scheme，必然可行）。
- 第一次触发若弹「是否允许」，选允许。
- 顺序不能反：先 CarWithin，后九号出行。CarWithin 一起来就在 `retry` 窗口里发心跳等仪表；
  随后你在九号出行点导航，仪表一进入接收态，CarWithin 立刻接上出画。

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


## 直接打开九号出行车辆页（build 20+）

open 现在除了 scheme，也可以写**完整 URL**（要做 percent 编码），这样一步就能把九号出行拉到车辆页：

`
carwithin://start?target=192.168.1.1&retry=180&wait=6&open=ninebot%3A%2F%2Fninebot.ninebot.cn%2FjumpToPage%3Fsource%3Dnative%26destination%3DRN_PAGE%26parameters%3D%257B%257D
`

等价于先启动 CarPlay，6 秒后打开：

`
ninebot://ninebot.ninebot.cn/jumpToPage?source=native&destination=RN_PAGE&parameters={}
`

实测 destination=RN_PAGE 会落在九号出行的「車控 / 設備」页；
ative 与 webview 没有反应。

## 蓝牙唤醒（build 21+，推荐）

从 build 21 起，九号 5 寸输出会**自己通过蓝牙把仪表唤醒到投屏接收态**，不再需要打开九号出行 App，
也不再需要 `open=` 参数。推荐链接：

```
carwithin://start?target=192.168.1.1&retry=180
```

流程：

1. 车辆通电、iPhone 蓝牙打开、手机连上仪表热点；
2. 触发链接 → CarWithin 启动本机 CarPlay，同时通过 BLE 依次发 `0x5B` / `0x5C` / `0x5D` / `0x71`；
3. **首次使用要配对**：App 会提示「车机已就绪！请现在短按一下车上的 P 键确认配对」，5 秒内按一下 P 键；
4. 配对成功后仪表进入投屏，画面自动开始推流；以后每次触发都不用再按 P。

日志里能看到的关键行：

- `蓝牙唤醒：扫描附近车辆…` → `开始 0x5B PRE_COMM`
- `车机已就绪！请现在短按一下车上的 P 键确认配对。`
- `仪表已确认导航开启（0x71 ACK）`

停止时 App 会发 `0x71` 停止指令让仪表退出投屏。

> BLE 唤醒逻辑移植自 [NinebotDashX](https://github.com/midi89888i/NinebotDashX)（AGPL-3.0-only）。
