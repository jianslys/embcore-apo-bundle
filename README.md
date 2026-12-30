# EMBCORE Equalizer APO Bundle (Win64)

Windows 10/11 64 位开箱即用 Equalizer APO 1.4.1 与双曲风预设分发包。

## 预设适用音乐说明

在 Equalizer APO Configuration Editor 中通过电源开关二选一切换：

- **`1_melodic_deep.txt`**：适用于**氛围电音、Melodic Techno、Organic Deep House、电影感暗夜电子**（如 Christian Löffler、Emmit Fenn、Ben Böhmer 等强调宽阔空间包裹感、温厚暗夜氛围与深海律动的曲目）。
- **`4_deep.txt`**（默认启用）：适用于**贴耳人声电子、快节奏流行电音、强瞬态鼓点与密集打击乐曲目**（如 Lunak 等强调近场人声表现、清晰沙锤/快板分离与干脆紧致低鼓的曲目）。

## 快速安装与使用

### 全新安装
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-APO-Bundle.ps1
```

自定义安装目录：
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-APO-Bundle.ps1 -InstallDir "D:\APO"
```

### 已安装 Equalizer APO（仅导入预设与插件）
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-APO-Bundle.ps1 -Mode PresetsOnly
```

### 校验与卸载
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Verify-APO-Bundle.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\Uninstall-APO-Bundle.ps1 -RemoveFiles
```

## 系统声音设置建议

打开声音控制面板 (`mmsys.cpl`) → 播放设备属性 → 高级：
1. 默认格式设为 **`24 位，48000 Hz`**；
2. 取消勾选 **`允许应用程序独占控制该设备`**。

## 第三方组件说明

- Equalizer APO 1.4.1：遵循 GPLv2 开源协议。
- Cockos ReaPlugs (`reajs.dll`, `reaxcomp-standalone.dll`)：详见 `payload/VSTPlugins/reaplugs_readme.txt`。
