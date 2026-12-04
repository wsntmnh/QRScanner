# 修复地点搜索 MKErrorDomain error 5 — 2.6.10 build 396

用户反馈：选择地点页打开后显示“查找失败：The operation couldn't be completed. (MKErrorDomain error 5.)”。

## 原因

- 截图里定位本身是好的（南京市江宁区，精度 ±6 米），失败的是附近推荐列表的数据接口
- MKErrorDomain error 5 = decodingFailed：地图服务返回的数据解析失败。
  推荐列表用的是 MKLocalPointsOfInterestRequest（兴趣点接口），这条接口在国内常解析失败，
  是苹果地图国内数据（高德）与该接口的已知兼容问题；反解析地址（CLGeocoder）和定位都不受影响
- 另外，原来的错误是直接把英文 NSError 原文显示出来，用户看不懂

## 修复（ContentView.swift，NearbyPlacePickerModel）

- 推荐列表加兜底：兴趣点接口失败时，自动用“公司 / 工厂”两个关键字在 2 公里内各搜一遍，
  合并去重、按距离排序再显示（关键字搜索走的是另一条接口，在国内能正常用）
- 兜底也拿不到结果时，显示中文提示“附近地点暂时加载不出来，请点刷新重试，或直接手动输入位置”，
  不再显示英文错误原文
- 关键字搜索失败也一样转成中文提示（解析失败 / 请求太频繁 / 服务器不可用 / 没找到地点）
- 加了请求代次：刷新或重新搜索后，旧请求的回调直接丢弃，不会覆盖新结果

## 注意

- 地图搜索只能在真机上验证，这台 Linux 机器编出来只保证能编译通过；
  如果兜底在真机上也搜不到（比如地图服务整体不可用），手动输入、常去地点收藏、锁定当前定位还能正常用
- 再不行的话，下一步可以接高德地图 SDK（需要申请高德开发者 Key），到时再说

版本号：MARKETING_VERSION 2.6.9 → 2.6.10，CURRENT_PROJECT_VERSION 395 → 396（Debug / Release 均已改）
