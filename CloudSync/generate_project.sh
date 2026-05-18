#!/bin/bash

# CloudSync - Generate Xcode Project Script
# 运行此脚本来生成Xcode项目

cd "$(dirname "$0")"

echo "正在生成Xcode项目..."
swift package resolve

echo ""
echo "✅ Swift包已配置完成"
echo ""
echo "使用方法："
echo "  方法1: 双击 Package.swift 直接在Xcode中打开"
echo "  方法2: 运行 'swift package generate-xcodeproj' 生成.xcodeproj文件"
echo ""
