@echo off
chcp 936 >nul
title ChronoClash 0.1.4 简体中文补丁 - 一键汉化 / 还原
echo.
echo  ChronoClash 0.1.4 简体中文补丁（启动器页面 + 启动器本体 + 游戏内界面 + 卡牌库）
echo  补丁可以放在任意位置，脚本会自动找到 ChronoClash 目录并安装。
echo  请确认 ChronoClash / SoloStone 启动器和炉石客户端都已关闭。
echo  反馈 / 交流群：QQ 群 696678494
echo.
echo   1 = 安装中文补丁（默认）
echo   2 = 还原为官方原版（英文界面；自动备份当前中文文件）
echo.

:ask
set /p mode=请选择 1 或 2，直接回车为 1:
if "%mode%"=="" goto install
if "%mode%"=="1" goto install
if "%mode%"=="2" goto restore
echo 输入无效，请输入 1 或 2。
goto ask

:install
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install_zh.ps1"
goto done

:restore
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install_zh.ps1" -Restore

:done
echo.
pause
