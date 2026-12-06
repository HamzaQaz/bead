#!/usr/bin/env bash
# Claude Code PreToolUse (Bash) hook: when Claude installs a package with
# `sudo pacman -S …`, ask for your password in bead's island instead.
#
# Claude's shell has no terminal, so sudo can't ask you anything there. This
# rewrites a plain repo install to
#     pkexec pacman -S --needed --noconfirm -- PACKAGES
# and pkexec asks your polkit agent (bead, on the island). The password goes
# from you straight to polkit: Claude never sees it. The rewritten command is
# returned as "ask", so Claude Code still shows it and waits for your yes;
# this hook never approves anything by itself.
#
# Only a single plain install is touched: `[sudo] pacman -S [--needed]
# [--noconfirm] PKG…`. Anything else (pipes, &&, other options, removals, the
# AUR) is left exactly as it was.
in=$(cat)
command -v jq >/dev/null || exit 0
[ "$(jq -r '.tool_name // empty' <<<"$in")" = Bash ] || exit 0
cmd=$(jq -r '.tool_input.command // empty' <<<"$in")

# the packages, or nothing when it isn't a plain install
packages() {
	local -a w
	read -r -a w <<<"$1"
	local i=0 op pkgs=()
	# only plain words: no quotes, $, `, ;, &, |, <, >, (, ), newlines
	[[ $1 == *[\"\'\$\`\;\&\|\<\>\(\)\\]* || $1 == *$'\n'* ]] && return 1
	[ "${w[0]}" = sudo ] && i=1
	[ "${w[i]}" = pacman ] || return 1
	op=${w[i + 1]}
	[ "$op" = -S ] || return 1 # not -Sy or -Syu: an upgrade stays yours
	for x in "${w[@]:i+2}"; do
		case $x in
		--needed | --noconfirm | --) ;;
		-*) return 1 ;;
		*) [[ $x =~ ^([a-z0-9-]+/)?[a-z0-9@_+][a-z0-9@._+-]*$ ]] || return 1; pkgs+=("$x") ;;
		esac
	done
	[ ${#pkgs[@]} -gt 0 ] || return 1
	printf '%s\n' "${pkgs[*]}"
}

pkgs=$(packages "$cmd") || exit 0
[ "${1:-}" = --packages ] && { echo "$pkgs"; exit 0; } # tests

# a polkit agent must be there to ask (bead's, or any other); otherwise
# pkexec has no way to reach you either: leave the command alone
share=${XDG_DATA_HOME:-$HOME/.local/share}/bead
if [ -z "${CLAUDE_INSTALL_FORCE:-}" ] &&
	! pgrep -f "polkit.*agent|hyprpolkitagent|polkit-gnome|polkit-kde|lxpolkit|mate-polkit|soteria" >/dev/null &&
	! qs -p "$share" ipc call polkit registered 2>/dev/null | grep -qx true; then
	exit 0
fi

new="pkexec pacman -S --needed --noconfirm -- $pkgs"
jq -c --arg new "$new" --arg pkgs "$pkgs" '{
	hookSpecificOutput: {
		hookEventName: "PreToolUse",
		permissionDecision: "ask",
		permissionDecisionReason: ("Installs " + $pkgs + ": your password is asked for on the island (polkit), never by Claude"),
		updatedInput: (.tool_input + {command: $new})
	}
}' <<<"$in"
