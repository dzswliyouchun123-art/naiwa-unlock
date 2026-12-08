# naiwa-unlock

NaiwaLiquid 授权门控解锁层，产物 `dist/NaiwaUnlock.dylib`（arm64，iOS 16+）。

下载：

```
https://raw.githubusercontent.com/dzswliyouchun123-art/naiwa-unlock/main/dist/NaiwaUnlock.dylib
```

## 用法

lcsign 导入 Naiwa 的 IPA，注入：

```
Payload/Naiwa.app/Frameworks/NaiwaLiquid.dylib
Payload/Naiwa.app/Frameworks/NaiwaUnlock.dylib
```

开全量重签，签名安装。

## 日志

过滤 `NaiwaUnlock`。

## 原理

`ensureUnlockedOrPrompt` 是运行时动态注册的 selector，静态 method_t 表里没有，
无法做二进制补丁。本 dylib 运行时遍历 ObjC 类表，替换该方法的实现，
并对 `NaiwaLiquid.*` / `NL*` / `QG3_*` 命名空间的授权 getter 统一返回 YES。

build trigger: 1
