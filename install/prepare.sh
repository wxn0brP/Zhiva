#!/bin/bash
set -Ee

LOG_FILE="${TMPDIR:-/tmp}/zhiva-install.log"

UI_ENABLED=0
UI_COLS=80
UI_LINES=24
UI_MESSAGE="Starting installer"
UI_WARNING=""
UI_STEPS=(Bun Git Libraries Setup Protocol)
UI_STATE=(pending pending pending pending pending)
UI_PERCENT=(10 28 46 66 86)
UI_LOGS=()

ui_size() {
	local size cols="" lines=""
	if command -v tput &> /dev/null; then
		cols="$(tput cols 2>/dev/null || true)"
		lines="$(tput lines 2>/dev/null || true)"
	fi
	if [ -z "$cols" ] || [ -z "$lines" ]; then
		size="$(stty size 2>/dev/null < /dev/tty || true)"
		if [ -n "$size" ]; then
			lines="${size% *}"
			cols="${size#* }"
		fi
	fi
	[[ "$cols" =~ ^[0-9]+$ ]] || cols=80
	[[ "$lines" =~ ^[0-9]+$ ]] || lines=24
	UI_COLS=$cols
	UI_LINES=$lines
}

ui_trunc() {
	local text="$1" max=$((UI_COLS - 1))
	[ "$max" -ge 1 ] || max=1
	if [ "${#text}" -gt "$max" ]; then
		if [ "$max" -le 3 ]; then
			text="${text:0:max}"
		else
			text="${text:0:$((max - 3))}..."
		fi
	fi
	printf '%s' "$text"
}

render_ui() {
	[ "$UI_ENABLED" -eq 1 ] || return 0
	ui_size
	if [ "$UI_COLS" -lt 1 ] || [ "$UI_LINES" -lt 1 ]; then
		return 0
	fi

	local i active_index=-1 success=0 failure=0 percent=0
	local filled=0 bar="" label color stage
	local header_lines=6 log_count=0 padding=0 total=0 visible_start=0

	for i in "${!UI_STATE[@]}"; do
		if [ "${UI_STATE[$i]}" = "active" ]; then
			active_index=$i
			break
		fi
	done
	if [ "${UI_STATE[4]}" = "done" ]; then
		success=1
	fi
	for i in "${!UI_STATE[@]}"; do
		if [ "${UI_STATE[$i]}" = "failed" ]; then
			failure=1
		fi
	done

	if [ "$success" -eq 1 ]; then
		percent=100
	elif [ "$active_index" -ge 0 ]; then
		percent=${UI_PERCENT[$active_index]}
	fi

	filled=$((percent * 20 / 100))
	for ((i = 0; i < 20; i++)); do
		if [ "$i" -lt "$filled" ]; then
			bar+="#"
		else
			bar+="-"
		fi
	done

	printf '\033[H\033[2J'
	printf '\033[36m%s\033[0m\n' "$(ui_trunc ' Zhiva Installer')"
	if [ -n "$UI_WARNING" ]; then
		printf '\033[33m%s\033[0m\n' "$(ui_trunc " $UI_WARNING")"
		header_lines=$((header_lines + 1))
	fi
	printf '\n'

	if [ "$UI_COLS" -ge 54 ] && [ "$UI_LINES" -ge 15 ]; then
		for i in "${!UI_STEPS[@]}"; do
			case "${UI_STATE[$i]}" in
				done)
					label="DONE"
					color="97;42"
					;;
				active)
					label="NOW "
					color="97;46"
					;;
				failed)
					label="FAIL"
					color="97;41"
					;;
				*)
					label="WAIT"
					color="97;100"
					;;
			esac
			printf ' \033[%sm %s %s \033[0m' "$color" "$label" "${UI_STEPS[$i]}"
		done
		printf '\n'
	else
		stage="Status"
		if [ "$active_index" -ge 0 ]; then
			stage=${UI_STEPS[$active_index]}
		elif [ "$success" -eq 1 ]; then
			stage="Complete"
		fi
		printf '\033[36m%s\033[0m\n' "$(ui_trunc " Stage: $stage")"
	fi

	printf '\n'
	printf '\033[36m%s\033[0m\n' "$(ui_trunc " Progress: [$bar] about $percent%")"
	printf '%s\n' "$(ui_trunc " $UI_MESSAGE")"

	if [ "$success" -eq 1 ]; then
		printf '\n'
		printf '\033[97;42m%s\033[0m\n' "$(ui_trunc ' INSTALLATION SUCCESSFUL')"
		printf '\033[32m%s\033[0m\n' "$(ui_trunc ' Zhiva is ready to use.')"
		header_lines=$((header_lines + 3))
	elif [ "$failure" -eq 1 ]; then
		printf '\n'
		printf '\033[97;41m%s\033[0m\n' "$(ui_trunc ' INSTALLATION FAILED')"
		printf '\033[31m%s\033[0m\n' "$(ui_trunc ' See the recent activity below for details.')"
		header_lines=$((header_lines + 3))
	fi

	log_count=$((UI_LINES - header_lines - 1))
	if [ "$log_count" -gt 8 ]; then
		log_count=8
	fi
	if [ "$log_count" -lt 0 ]; then
		log_count=0
	fi

	if [ "$log_count" -gt 0 ]; then
		padding=$((UI_LINES - 2 - header_lines - log_count))
		if [ "$padding" -lt 0 ]; then
			padding=0
		fi
		for ((i = 0; i < padding; i++)); do
			printf '\n'
		done
		printf '\033[90m%s\033[0m\n' " Recent activity"
		total=${#UI_LOGS[@]}
		visible_start=$((total - log_count))
		if [ "$visible_start" -lt 0 ]; then
			visible_start=0
		fi
		for ((i = visible_start; i < total; i++)); do
			printf ' %s\n' "$(ui_trunc "${UI_LOGS[$i]}")"
		done
	fi
}

ui_enable() {
	if [ ! -t 1 ] || [ -n "${NO_COLOR:-}" ]; then
		return 0
	fi
	ui_size
	if [ "$UI_COLS" -lt 54 ] || [ "$UI_LINES" -lt 14 ]; then
		return 0
	fi
	UI_ENABLED=1
	render_ui
}

ui_step() {
	local name="$1" message="$2" i index=-1
	for i in "${!UI_STEPS[@]}"; do
		if [ "${UI_STEPS[$i]}" = "$name" ]; then
			index=$i
			break
		fi
	done
	if [ "$name" = "Complete" ]; then
		for i in "${!UI_STATE[@]}"; do
			UI_STATE[$i]="done"
		done
	elif [ "$index" -ge 0 ]; then
		for ((i = 0; i < index; i++)); do
			UI_STATE[$i]="done"
		done
		UI_STATE[$index]="active"
	fi
	if [ -n "$message" ]; then
		UI_MESSAGE=$message
	fi
	render_ui
}

ui_log() {
	local message="$1" timestamp count
	timestamp="$(date '+%Y-%m-%d %H:%M:%S')"
	printf '%s - %s\n' "$timestamp" "$message" >> "$LOG_FILE"
	if [ "$UI_ENABLED" -eq 1 ]; then
		UI_LOGS+=("$message")
		count=${#UI_LOGS[@]}
		if [ "$count" -gt 40 ]; then
			UI_LOGS=("${UI_LOGS[@]:1}")
		fi
		render_ui
	else
		printf '%s\n' "$message"
	fi
}

ui_run() {
	if [ "$UI_ENABLED" -eq 0 ]; then
		"$@"
		return
	fi
	local output status line
	output="$(mktemp "${TMPDIR:-/tmp}/zhiva-install.XXXXXX")"
	set +e
	"$@" > "$output" 2>&1
	status=$?
	set -e
	while IFS= read -r line || [ -n "$line" ]; do
		ui_log "$line"
	done < "$output"
	rm -f "$output"
	return "$status"
}

ui_fail() {
	trap - ERR
	set +e
	local message="$1" i
	for i in "${!UI_STATE[@]}"; do
		if [ "${UI_STATE[$i]}" = "active" ]; then
			UI_STATE[$i]="failed"
			break
		fi
	done
	UI_MESSAGE="Installation failed"
	ui_log "[Z-IST-ERROR] $message"
	ui_log "Full log: $LOG_FILE"
	exit 1
}

shell_rc_file() {
	case "${SHELL:-}" in
		*/zsh) printf '%s' "$HOME/.zshrc" ;;
		*/bash) printf '%s' "$HOME/.bashrc" ;;
		*/fish) printf '%s' "$HOME/.config/fish/config.fish" ;;
	esac
}

add_to_session_path() {
	case ":$PATH:" in
		*":$1:"*)
			;;
		*)
			export PATH="$1:$PATH"
			;;
	esac
}

ensure_path_entry() {
	local dir="$1" marker="$2" rc line
	rc="$(shell_rc_file)"

	if [ -z "$rc" ]; then
		return 1
	fi

	if [ -f "$rc" ] && grep -v '^[[:space:]]*#' "$rc" 2>/dev/null | grep -Fq "$marker"; then
		ui_log "$dir is already on PATH via $rc."
		return 0
	fi

	if [ "${rc##*/}" = "config.fish" ]; then
		line="fish_add_path \"$dir\""
	else
		line="export PATH=\"$dir:\$PATH\""
	fi

	mkdir -p "$(dirname "$rc")" 2>/dev/null || true
	if printf '\n%s\n' "$line" >> "$rc" 2>/dev/null; then
		ui_log "Added $dir to PATH in $rc."
		ui_log "Restart your shell or run: source $rc"
		return 0
	fi
	return 1
}

check_shell() {
	if [ -n "$(shell_rc_file)" ]; then
		return 0
	fi
	UI_WARNING="Unknown shell (${SHELL:-unset}): PATH entries will not be added to your shell config."
	ui_log "[Z-IST-1-23] $UI_WARNING"
}

check_bun() {
	ui_step "Bun" "Checking Bun"
	if ! command -v bun &> /dev/null; then
		ui_log "[Z-IST-1-01] bun is not installed."
		ui_log "[Z-IST-1-02] Installing bun..."
		ui_run bash -c 'curl -fsSL https://bun.sh/install | bash'

		add_to_session_path "$HOME/.bun/bin"
		ui_log "[Z-IST-1-03] Added ~/.bun/bin to PATH for current session."
		if ! ensure_path_entry "$HOME/.bun/bin" ".bun/bin"; then
			ui_log "[Z-IST-1-04] 💜 Add this line to your shell config:"
			ui_log "             export PATH=\"\$HOME/.bun/bin:\$PATH\""
		fi
	else
		ui_log "[Z-IST-1-06] 💜 bun $(bun --version) is installed."

		local major
		major="$(bun --version | cut -d. -f1)"
		if [ "$major" -lt 1 ] 2>/dev/null; then
			ui_log "[Z-IST-1-21] Warning: bun $(bun --version) is old. Update it with 'bun upgrade'."
		fi
	fi
}

check_git() {
	ui_step "Git" "Checking Git"
	if ! command -v git &> /dev/null; then
		ui_fail "[Z-IST-1-07] Error: git is not installed. Please install git manually."
	else
		ui_log "[Z-IST-1-08] 💜 git is installed."
	fi
}

check_libs() {
	ui_step "Libraries" "Checking system libraries"

	if [ "$(uname -s)" != "Linux" ]; then
		ui_log "Skipping system libraries check (not Linux)."
		return 0
	fi
	ui_log "[Z-IST-1-15] Checking system libraries..."

	if command -v apt-get &> /dev/null; then
		INSTALL_HINT="sudo apt install libwebkit2gtk-4.1-0 libgtk-3-0 xdg-utils"
	elif command -v dnf &> /dev/null; then
		INSTALL_HINT="sudo dnf install webkit2gtk4.1 gtk3 xdg-utils"
	elif command -v pacman &> /dev/null; then
		INSTALL_HINT="sudo pacman -S webkit2gtk-4.1 gtk3 xdg-utils"
	elif command -v zypper &> /dev/null; then
		INSTALL_HINT="sudo zypper install libwebkit2gtk-4_1-0 libgtk-3-0 xdg-utils"
	else
		INSTALL_HINT="install the WebKitGTK 4.1, GTK 3 and xdg-utils packages for your distribution"
	fi

	WEBKIT_OK=0
	if command -v pkg-config &> /dev/null; then
		if pkg-config --exists webkit2gtk-4.1 2>/dev/null || pkg-config --exists webkit2gtk-4.0 2>/dev/null; then
			WEBKIT_OK=1
		fi
	fi
	if [ $WEBKIT_OK -eq 0 ] && command -v ldconfig &> /dev/null; then
		if ldconfig -p 2>/dev/null | grep -q 'libwebkit2gtk-4.1' || ldconfig -p 2>/dev/null | grep -q 'libwebkit2gtk-4.0'; then
			WEBKIT_OK=1
		fi
	fi

	if [ $WEBKIT_OK -eq 1 ]; then
		ui_log "[Z-IST-1-16] 💜 WebKitGTK found."
	else
		ui_log "[Z-IST-1-17] Warning: WebKitGTK was not found. The native window will not start;"
		ui_log "             applications will open in your browser instead."
		ui_log "             Install it with: $INSTALL_HINT"
	fi

	if ! command -v xdg-open &> /dev/null || ! command -v xdg-mime &> /dev/null; then
		ui_log "[Z-IST-1-18] Warning: xdg-utils was not found. Desktop shortcuts and the"
		ui_log "             zhiva:// protocol will not work."
		ui_log "             Install them with: $INSTALL_HINT"
	fi
}

setup_zhiva() {
	ui_step "Setup" "Setting up Zhiva"

	mkdir -p "$HOME/.zhiva/bin"
	if [ ! -d "$HOME/.zhiva/scripts" ]; then
		ui_run git clone https://github.com/wxn0brP/Zhiva-scripts.git "$HOME/.zhiva/scripts"
	else
		ui_run git -C "$HOME/.zhiva/scripts" pull
	fi
	cp "$HOME/.zhiva/scripts/package.json" "$HOME/.zhiva/package.json"
	cd "$HOME/.zhiva"
	ui_run bun install --production --force
	ui_run bun run "$HOME/.zhiva/scripts/src/cli.ts" self
	ui_log "[Z-IST-1-09] 💜 Zhiva-scripts is installed."

	ln -sf "$HOME/.zhiva/scripts/src/cli.ts" "$HOME/.zhiva/bin/zhiva"
	chmod +x "$HOME"/.zhiva/bin/*
}

setup_protocol() {
	ui_step "Protocol" "Installing Zhiva protocol"
	ui_log "[Z-IST-1-10] 💜 Installing Zhiva protocol..."

	DESKTOP_FILE="$HOME/.local/share/applications/zhiva-protocol.desktop"
	mkdir -p "$(dirname "$DESKTOP_FILE")"

	BUN_BIN="$(command -v bun || true)"
	if [ -z "$BUN_BIN" ]; then
		BUN_BIN="$HOME/.bun/bin/bun"
	fi

	cat > "$DESKTOP_FILE" <<EOF
[Desktop Entry]
Name=Zhiva
Exec=sh -c '"$BUN_BIN" run "$HOME/.zhiva/bin/zhiva" protocol %u'
Type=Application
Terminal=false
MimeType=x-scheme-handler/zhiva
EOF

	chmod +x "$DESKTOP_FILE"

	CURRENT_HANDLER="$(xdg-mime query default x-scheme-handler/zhiva 2>/dev/null || echo "")"
	if [ "$CURRENT_HANDLER" != "$(basename "$DESKTOP_FILE")" ]; then
		if xdg-mime default "$(basename "$DESKTOP_FILE")" x-scheme-handler/zhiva; then
			ui_log "[Z-IST-1-11] Zhiva protocol installed!"
		else
			ui_log "[Z-IST-1-12] Warning: Failed to register Zhiva protocol. Make sure xdg-utils is installed."
		fi
	else
		ui_log "[Z-IST-1-13] Zhiva protocol is already registered."
	fi
}

finish() {
	ui_log "[Z-IST-1-20] Checking the installation..."

	if ! ui_run "$HOME/.zhiva/bin/zhiva" doctor; then
		ui_log "[Z-IST-1-21] Some checks failed. Fix them before installing applications."
	fi

	add_to_session_path "$HOME/.zhiva/bin"
	if ! ensure_path_entry "$HOME/.zhiva/bin" ".zhiva/bin"; then
		local rc
		rc="$(shell_rc_file)"
		if [ -n "$rc" ]; then
			ui_log "[Z-IST-1-22] Could not add $HOME/.zhiva/bin to PATH in $rc."
		else
			ui_log "[Z-IST-1-22] Could not add $HOME/.zhiva/bin to PATH automatically."
		fi
		ui_log "             Add this line to your shell config:"
		ui_log "             export PATH=\"\$HOME/.zhiva/bin:\$PATH\""
	fi

	ui_step "Complete" "Installation complete"
}

main() {
	ui_enable
	check_shell
	check_bun
	check_git
	check_libs
	setup_zhiva
	setup_protocol
	finish
}

trap 'ui_fail "Line $LINENO: $BASH_COMMAND"' ERR
main
