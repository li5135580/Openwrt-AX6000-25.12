#!/bin/bash

#安装和更新软件包
UPDATE_PACKAGE() {
	local PKG_NAME=$1
	local PKG_REPO=$2
	local PKG_BRANCH=$3
	local PKG_SPECIAL=$4
	local PKG_LIST=("$PKG_NAME" $5)  # 第5个参数为自定义名称列表
	local REPO_NAME=${PKG_REPO#*/}

	echo " "

	# 删除本地可能存在的不同名称的软件包
	for NAME in "${PKG_LIST[@]}"; do
		# 查找匹配的目录
		echo "Search directory: $NAME"
		local FOUND_DIRS
		FOUND_DIRS=$(find ../feeds/luci/ ../feeds/packages/ -maxdepth 3 -type d -iname "*$NAME*" 2>/dev/null)

		# 删除找到的目录
		if [ -n "$FOUND_DIRS" ]; then
			while read -r DIR; do
				rm -rf "$DIR"
				echo "Delete directory: $DIR"
			done <<< "$FOUND_DIRS"
		else
			echo "Not found directory: $NAME"
		fi
	done

	# 克隆 GitHub 仓库
	git clone --depth=1 --single-branch --branch "$PKG_BRANCH" "https://github.com/$PKG_REPO.git"

	local PKG_COMMIT
	PKG_COMMIT=$(git -C "$REPO_NAME" rev-parse --short HEAD 2>/dev/null || echo unknown)
	if [ -n "$GITHUB_WORKSPACE" ]; then
		echo "$PKG_NAME $PKG_REPO $PKG_BRANCH $PKG_COMMIT" >> "$GITHUB_WORKSPACE/package-versions.txt"
	fi

	# 处理克隆的仓库
	if [[ "$PKG_SPECIAL" == "pkg" ]]; then
		find "./$REPO_NAME"/*/ -maxdepth 3 -type d -iname "*$PKG_NAME*" -prune -exec cp -rf {} ./ \;
		rm -rf "./$REPO_NAME/"
	elif [[ "$PKG_SPECIAL" == "name" ]]; then
		mv -f "$REPO_NAME" "$PKG_NAME"
	fi
}

# 本仓库自带插件（Package/ 目录，不依赖外部仓库，PURE/PLUS 均集成）
if [ -n "$GITHUB_WORKSPACE" ] && [ -d "$GITHUB_WORKSPACE/Package" ]; then
	cp -rf "$GITHUB_WORKSPACE/Package/"* ./
	echo "[+] Local packages copied from repository."
fi

# 自愈：feeds 中 rust 1.96.0 的 download-ci-llvm 预编译制品已被 rust 官方清理
# （ci-artifacts.rust-lang.org 返回 404，host rust 编译必挂；2026-11-12 起 25.12 仓库即因此失败）。
# 上游 openwrt/packages 已在 1.96.1 修复（改 download-ci-llvm=false，master 构建已验证可行），
# 但 immortalwrt/packages 的 openwrt-25.12 分支未跟进，故按上游修法本地打补丁；feed 跟进后条件自动失效。
RUST_MK="../feeds/packages/lang/rust/Makefile"
if [ -f "$RUST_MK" ] && grep -q '^PKG_VERSION:=1\.96\.0$' "$RUST_MK" && grep -q 'download-ci-llvm=true' "$RUST_MK"; then
	sed -i \
		-e 's/^PKG_VERSION:=1\.96\.0$/PKG_VERSION:=1.96.1/' \
		-e 's/^PKG_RELEASE:=.*$/PKG_RELEASE:=1/' \
		-e 's/^PKG_HASH:=.*$/PKG_HASH:=77a6ff3003a4ad0cb00697b043c879e3e1a15d945b1a1f63818903bfc3fa8b98/' \
		-e 's/--set=llvm\.download-ci-llvm=true/--set=llvm.download-ci-llvm=false/' \
		"$RUST_MK"
	sed -i '/^[[:space:]]*--ci false[[:space:]]*\\$/d' "$RUST_MK"
	echo "[!] rust 1.96.0 的 CI LLVM 制品已过期，已按上游 1.96.1 修法本地补丁（download-ci-llvm=false）"
fi

# 调用示例
# UPDATE_PACKAGE "OpenAppFilter" "destan19/OpenAppFilter" "master" "" "custom_name1 custom_name2"
# UPDATE_PACKAGE "open-app-filter" "destan19/OpenAppFilter" "master" "" "luci-app-appfilter oaf" 这样会把原有的open-app-filter，luci-app-appfilter，oaf相关组件删除，不会出现coremark错误。

# UPDATE_PACKAGE "包名" "项目地址" "项目分支" "pkg/name，可选，pkg为从大杂烩中单独提取包名插件；name为重命名为包名"
#UPDATE_PACKAGE "argon" "sbwml/luci-theme-argon" "openwrt-25.12"
#UPDATE_PACKAGE "aurora" "ones20250/luci-theme-aurora" "master"
#UPDATE_PACKAGE "aurora-config" "ones20250/luci-app-aurora-config" "master"
#UPDATE_PACKAGE "kucat" "sirpdboy/luci-theme-kucat" "master"
#UPDATE_PACKAGE "kucat-config" "sirpdboy/luci-app-kucat-config" "master"

#UPDATE_PACKAGE "homeproxy" "ones20250/homeproxy" "master"
#UPDATE_PACKAGE "momo" "nikkinikki-org/OpenWrt-momo" "main"
#UPDATE_PACKAGE "nikki" "nikkinikki-org/OpenWrt-nikki" "main"
if [[ "${WRT_PROFILE^^}" != "PURE" ]]; then
	# OpenClash LuCI 入口随 "pkg" 通配一并提取，核心二进制由运行时自行下载。
	UPDATE_PACKAGE "openclash" "vernesong/OpenClash" "master" "pkg"
	# PassWall 系列（一代/二代及 passwall_packages 依赖 feed）已整体移除：
	# 与 OpenClash 双代理栈重复，两套核心占体积大头
	# 分区扩容与网络唤醒：源码仅 PLUS/PROMAX 版拉取，PURE 中同名 =y 配置因无源码自动失效
	UPDATE_PACKAGE "partexp" "sirpdboy/luci-app-partexp" "main"
	# 唤醒增强已更名为 wolultra（wolplus/timewol 上游已移除）
	UPDATE_PACKAGE "viking" "ones20250/packages" "main" "" "luci-app-wolultra"

	# 临时规避：上游 miniupnpd 2.3.11 与自带补丁漂移（本地对 2.3.11 源码
	# 干跑实测：020/030/040 失败，010/900 正常），这些是加固/日志/兼容类
	# 补丁，缺失不影响功能，先移除保证可编译；上游刷新后此条件自动失效
	MK="../feeds/packages/net/miniupnpd/Makefile"
	PDIR="../feeds/packages/net/miniupnpd/patches"
	if [ -f "$MK" ] && grep -q "^PKG_VERSION:=2\.3\.11" "$MK" && [ -d "$PDIR" ]; then
		rm -f "$PDIR/020-descr-filter-fix.patch" "$PDIR/030-allow-private-fix.patch" "$PDIR/040-improve-logging.patch"
		echo "[!] miniupnpd 020/030/040 补丁与 2.3.11 漂移，已临时移除（保留 010/900，等上游刷新）"
	fi
	# Design 主题必须用 js 分支（JS/ucode 版，适配 21.x-24.x+ 新 LuCI）；
	# main 分支是旧 Lua 模板版，新 LuCI 上一进后台就崩（__entries nil），切勿用 main
	UPDATE_PACKAGE "luci-theme-design" "0x676e67/luci-theme-design" "js"
	# js 分支只跟随系统亮暗（无 UI 开关），改为恒亮色：作废暗色媒体查询
	sed -i 's/@media (prefers-color-scheme: dark)/@media (prefers-color-scheme: never)/g' luci-theme-design/htdocs/luci-static/design/css/style.css
	# luci-app-design-config 是给 main（Lua）分支配套的，js 分支不读它的配置，勿克隆
	# Alpha 主题同为旧 Lua 模板实现，不兼容新 LuCI，勿加回
fi

# SongLoft 已于 2026-10-20 移除（版本跟进机制连续引发构建失败）。
# 如需恢复：取消 Config/GENERAL_AX6000_PROMAX.txt 中两行注释，并恢复此处克隆段。

#UPDATE_PACKAGE "mosdns" "sbwml/luci-app-mosdns" "v5" "" "v2dat"

#UPDATE_PACKAGE "luci-app-tailscale" "asvow/luci-app-tailscale" "main"

#UPDATE_PACKAGE "ddns-go" "sirpdboy/luci-app-ddns-go" "main"
#UPDATE_PACKAGE "diskman" "lisaac/luci-app-diskman" "master"
#UPDATE_PACKAGE "easytier" "EasyTier/luci-app-easytier" "main"
#UPDATE_PACKAGE "gecoosac" "laipeng668/luci-app-gecoosac" "main"
#UPDATE_PACKAGE "netspeedtest" "sirpdboy/netspeedtest" "main" "" "homebox speedtest"
#UPDATE_PACKAGE "openlist2" "sbwml/luci-app-openlist2" "main"
#UPDATE_PACKAGE "partexp" "sirpdboy/luci-app-partexp" "main"
#UPDATE_PACKAGE "qbittorrent" "sbwml/luci-app-qbittorrent" "master" "" "qt6base qt6tools rblibtorrent"
#UPDATE_PACKAGE "qmodem" "FUjr/QModem" "main"
#UPDATE_PACKAGE "quickfile" "sbwml/luci-app-quickfile" "main"
#局域网唤醒
#UPDATE_PACKAGE "viking" "ones20250/packages" "main" "" "luci-app-timewol luci-app-wolplus"
#UPDATE_PACKAGE "vnt" "lmq8267/luci-app-vnt" "main"

#更新软件包版本
UPDATE_VERSION() {
	local PKG_NAME=$1
	local PKG_MARK=${2:-false}
	local PKG_FILES=$(find ./ ../feeds/packages/ -maxdepth 3 -type f -wholename "*/$PKG_NAME/Makefile")

	if [ -z "$PKG_FILES" ]; then
		echo "$PKG_NAME not found!"
		return
	fi

	echo -e "\n$PKG_NAME version update has started!"

	for PKG_FILE in $PKG_FILES; do
		local PKG_REPO=$(grep -Po "PKG_SOURCE_URL:=https://.*github.com/\K[^/]+/[^/]+(?=.*)" $PKG_FILE)
		local PKG_TAG=$(curl -sL "https://api.github.com/repos/$PKG_REPO/releases" | jq -r "map(select(.prerelease == $PKG_MARK)) | first | .tag_name")

		local OLD_VER=$(grep -Po "PKG_VERSION:=\K.*" "$PKG_FILE")
		local OLD_URL=$(grep -Po "PKG_SOURCE_URL:=\K.*" "$PKG_FILE")
		local OLD_FILE=$(grep -Po "PKG_SOURCE:=\K.*" "$PKG_FILE")
		local OLD_HASH=$(grep -Po "PKG_HASH:=\K.*" "$PKG_FILE")

		local PKG_URL=$([[ "$OLD_URL" == *"releases"* ]] && echo "${OLD_URL%/}/$OLD_FILE" || echo "${OLD_URL%/}")

		local NEW_VER=$(echo $PKG_TAG | sed -E 's/[^0-9]+/\./g; s/^\.|\.$//g')
		local NEW_URL=$(echo $PKG_URL | sed "s/\$(PKG_VERSION)/$NEW_VER/g; s/\$(PKG_NAME)/$PKG_NAME/g")
		local NEW_HASH=$(curl -sL "$NEW_URL" | sha256sum | cut -d ' ' -f 1)

		echo "old version: $OLD_VER $OLD_HASH"
		echo "new version: $NEW_VER $NEW_HASH"

		if [[ "$NEW_VER" =~ ^[0-9].* ]] && dpkg --compare-versions "$OLD_VER" lt "$NEW_VER"; then
			sed -i "s/PKG_VERSION:=.*/PKG_VERSION:=$NEW_VER/g" "$PKG_FILE"
			sed -i "s/PKG_HASH:=.*/PKG_HASH:=$NEW_HASH/g" "$PKG_FILE"
			echo "$PKG_FILE version has been updated!"
		else
			echo "$PKG_FILE version is already the latest!"
		fi
	done
}

#UPDATE_VERSION "软件包名" "测试版，true，可选，默认为否"
#UPDATE_VERSION "sing-box"
