# ~/.bashrc: executed by bash(1) for non-login shells.
# see /usr/share/doc/bash/examples/startup-files (in the package bash-doc)
# for examples

# Add user-local binaries; Claude Code installs claude here.
if [ -d "$HOME/.local/bin" ]; then
  case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) export PATH="$HOME/.local/bin:$PATH" ;;
  esac
fi

# If not running interactively, don't do anything
case $- in
*i*) ;;
*) return ;;
esac

# Source environment files from ~ and ~/.config
if [ -f /usr/local/bin/os/source_env_files.sh ]; then
  source /usr/local/bin/os/source_env_files.sh
fi

# append to the history file, don't overwrite it
shopt -s histappend

# don't put duplicate lines or lines starting with space in the history.
# See bash(1) for more options
export HISTCONTROL=ignoreboth
export HISTIGNORE='ls:ll:cd:pwd:bg:fg:history'
# for setting history length see HISTSIZE and HISTFILESIZE in bash(1)
export HISTSIZE=1000000
export HISTFILESIZE=10000000

# check the window size after each command and, if necessary,
# update the values of LINES and COLUMNS.
shopt -s checkwinsize

# If set, the pattern "**" used in a pathname expansion context will
# match all files and zero or more directories and subdirectories.
#shopt -s globstar

# make less more friendly for non-text input files, see lesspipe(1)
[ -x /usr/bin/lesspipe ] && eval "$(SHELL=/bin/sh lesspipe)"

# set variable identifying the chroot you work in (used in the prompt below)
if [ -z "${debian_chroot:-}" ] && [ -r /etc/debian_chroot ]; then
  debian_chroot=$(cat /etc/debian_chroot)
fi

# set a fancy prompt (non-color, unless we know we "want" color)
case "$TERM" in xterm-color | *-256color) color_prompt=yes ;;
esac

# TODO: how does this work on Arch...?
# If this is an xterm set the title to user@host:dir
case "$TERM" in xterm* | rxvt*)
  PS1="\[\e]0;${debian_chroot:+($debian_chroot)}\u@\h: \w\a\]$PS1"
  ;;
*) ;;
esac

# Keep the tmux pane title tracking the host you're actually on. The PS1 title
# escape above only fires for xterm/rxvt, so inside tmux (screen-256color) — and
# especially when you ssh into a box and launch a TUI — the pane keeps showing
# the local hostname. Stamp the destination on connect and restore on return.
ssh() {
  local _host _rc
  _host=$(command ssh -G "$@" 2>/dev/null | awk '/^hostname /{print $2; exit}')
  [ -n "$_host" ] || _host="${@: -1}"
  printf '\033]2;%s\033\\' "$_host"
  command ssh "$@"
  _rc=$?
  printf '\033]2;%s\033\\' "$(hostname -s)"
  return $_rc
}

# enable color support of ls and also add handy aliases
if [ -x /usr/bin/dircolors ]; then
  test -r ~/.dircolors && eval "$(dircolors -b ~/.dircolors)" || eval "$(dircolors -b)"
  alias ls='ls --color=auto'
  #alias dir='dir --color=auto'
  #alias vdir='vdir --color=auto'

  alias grep='grep --color=auto'
  alias fgrep='fgrep --color=auto'
  alias egrep='egrep --color=auto'
fi

# colored GCC warnings and errors
#export GCC_COLORS='error=01;31:warning=01;35:note=01;36:caret=01;32:locus=01:quote=01'

# some more ls aliases
alias ll='ls -alF'
alias la='ls -A'
alias l='ls -CF'

# Add an "alert" alias for long running commands.  Use like so:
#   sleep 10; alert
alias alert='notify-send --urgency=low -i "$([ $? = 0 ] && echo terminal || echo error)" "$(history|tail -n1|sed -e '\''s/^\s*[0-9]\+\s*//;s/[;&|]\s*alert$//'\'')"'
alias gnome-control-center="env XDG_CURRENT_DESKTOP=GNOME gnome-control-center"

# Alias definitions.
# You may want to put all your additions into a separate file like
# ~/.bash_aliases, instead of adding them here directly.
# See /usr/share/doc/bash-doc/examples in the bash-doc package.

if [ -f ~/.bash_aliases ]; then
  . ~/.bash_aliases
fi

# enable programmable completion features (you don't need to enable
# this, if it's already enabled in /etc/bash.bashrc and /etc/profile
# sources /etc/bash.bashrc).
if ! shopt -oq posix; then
    if [ -f /usr/share/bash-completion/bash_completion ]; then
        . /usr/share/bash-completion/bash_completion
    elif [ -f /etc/bash_completion ]; then
        . /etc/bash_completion
    fi
fi

#########################################################################################################
#################################### Custom Configurations (Shared) #####################################
#########################################################################################################

parse_git_branch() {
  if [ "$(git rev-parse --is-inside-work-tree 2>/dev/null)" = "true" ]; then
    git branch 2>/dev/null | sed -e '/^[^*]/d' -e 's/* \(.*\)/(\1)/'
  else
    echo ""
  fi
}

# Directory history: `cd` records where you came from, so `popdir` walks back
# through everywhere you've been. `pushdir` with no args marks the current
# directory before you wander off; `dirhist` lists the stack newest-first, and
# `popdir N` jumps straight to the Nth entry it shows.
DIRHIST_MAX=50
DIRHIST=()

_dirhist_push() {
  DIRHIST[${#DIRHIST[@]}]="$1"
  while [ ${#DIRHIST[@]} -gt "$DIRHIST_MAX" ]; do
    DIRHIST=("${DIRHIST[@]:1}")
  done
}

# Change NodeJS version when entering specified directories. Kept separate from
# the cd wrapper so popdir can move without recording, otherwise repeated
# popdir calls just ping-pong between the last two directories.
_cd_nohist() {
  builtin cd "$@" || return
  if [ -f .nvmrc ]; then
    nvm use
  fi
}

cd() {
  local prev="$PWD"
  _cd_nohist "$@" || return
  [ "$PWD" = "$prev" ] || _dirhist_push "$prev"
}

pushdir() {
  if [ $# -gt 0 ]; then
    cd "$@"
  else
    _dirhist_push "$PWD"
  fi
}

popdir() {
  local count="${1:-1}" target="" last
  while [ "$count" -gt 0 ] && [ ${#DIRHIST[@]} -gt 0 ]; do
    last=$((${#DIRHIST[@]} - 1))
    target="${DIRHIST[$last]}"
    unset "DIRHIST[$last]"
    count=$((count - 1))
  done
  if [ -z "$target" ]; then
    echo "popdir: directory history is empty" >&2
    return 1
  fi
  _cd_nohist "$target"
}

dirhist() {
  local i
  for ((i = ${#DIRHIST[@]} - 1; i >= 0; i--)); do
    printf '%3d  %s\n' "$((${#DIRHIST[@]} - i))" "${DIRHIST[$i]}"
  done
}

# Take over the muscle-memory names. The builtins are still reachable as
# `builtin pushd` / `builtin popd` if something needs the real stack.
alias pushd=pushdir
alias popd=popdir
alias dirs=dirhist

# export color prompt
# export PS1="\[\e[36m\][\[\e[m\]\[\e[33m\]\u\[\e[m\]\[\e[31m\]@\[\e[m\]\[\e[36m\]\h\[\e[m\]:\[\e[36m\]\w\[\e[m\]\[\e[36m\]]\[\e[m\]\[\e[36;36m\]\\$\[\e[m\] "
# export PS1="\[\e[36m\][\[\e[m\]\[\e[33m\]\u\[\e[m\]\[\e[31m\]@\[\e[m\]\[\e[36m\]\h\[\e[m\]:\[\e[36m\]\w\[\e[m\]\[\e[32m\]\$(parse_git_branch)\[\e[m\]\]\e[36;36m\]]\\$\e[m\] "
BLUE="\[\e[36m\]"
GREEN="\[\e[32m\]"
RED="\[\e[31m\]"
YELLOW="\[\e[33m\]"
WHITE="\[\e[m\]"
DOLLAR_SIGN="\\$"
export PS1="${BLUE}[${YELLOW}\u${RED}@${BLUE}\h${WHITE}:${BLUE}\w${GREEN}\$(parse_git_branch)${BLUE}]${DOLLAR_SIGN} ${WHITE}"

# Save original prompt
ORIG_PS1="$PS1"

# Variable to hold PID
CMD_PID=""

# Function to update prompt with PID
update_prompt_with_pid() {
  if [[ -n "$CMD_PID" ]]; then
    PS1="[PID:$CMD_PID] $ORIG_PS1"
  else
    PS1="$ORIG_PS1"
  fi
}

# Function to capture the start time
preexec_invoke_cmd() {
  # Store the start time as soon as the user presses Enter
  export START_TIME=$(date +%s%N)
  [[ "$BASH_COMMAND" != "$PROMPT_COMMAND" ]] && CMD_PID=$! # && update_prompt_with_pid
}

# Function to calculate and display the elapsed time after a command finishes
precmd_invoke_cmd() {
  # Only calculate the elapsed time if START_TIME is set
  if [[ -n "$START_TIME" ]]; then
    END_TIME=$(date +%s%N)

    # Calculate the elapsed time in milliseconds
    ELAPSED_TIME=$((($END_TIME - $START_TIME) / 10000))

    if (($ELAPSED_TIME > 1000)); then
      # Display the elapsed time for the command
      echo "⏱️  ${ELAPSED_TIME}ms"
    fi

    # Cleanup the START_TIME variable
    unset START_TIME
  fi
}

# Add the DEBUG trap to capture the start time for each command
trap 'preexec_invoke_cmd' DEBUG

# Trap after command finishes
trap 'CMD_PID=""; update_prompt_with_pid' RETURN

# Add the PROMPT_COMMAND to run the function after a command finishes
export PROMPT_COMMAND='precmd_invoke_cmd; history -a; history -n; update_prompt_with_pid'

export BROWSER=/usr/bin/google-chrome-stable
export EDITOR=/usr/bin/vim

alias barrier='/usr/local/bin/barrier-2.1.2/barrier-2.1.2-startup'
alias xdotool='/usr/bin/xdotool'
alias gitgraph='/usr/bin/git log --all --decorate --graph --oneline'
alias trello="$(npm list -g | head -1)/node_modules/trello-cli/bin/trello"

# Wrap claude to add -y/--yolo shorthand for --dangerously-skip-permissions
claude() {
  local args=()
  for arg in "$@"; do
    if [[ "$arg" == "-y" || "$arg" == "--yolo" ]]; then
      args+=("--dangerously-skip-permissions")
    else
      args+=("$arg")
    fi
  done
  command claude "${args[@]}"
}

# global sendkey function
grabwindow() { xdotool windowactivate $(xdotool search --name "$1"); }
keystroketowindow() {
  echo $3
  grabwindow "$2" && xdotool key "$1"
  sleep 1
}

export PYTHONDONTWRITEBYTECODE=True

# this enables syntax highlighting in Termite
export TERM=xterm-256color

export NVM_DIR=~/.nvm
source ~/.nvm/nvm.sh

export CDPATH=.:..:../..:$HOME:$HOME/src:$HOME/Projects:$HOME/Coding

# add all utils (and scripts within .config) to PATH
export PATH="$(find /usr/local/bin -maxdepth 1 -type d 2>/dev/null | paste -sd: -):$PATH"
#export PATH="$(find ~/.config/ -type d -printf ":%p"):$PATH"
export PATH=$PATH:/opt/sonar/bin

#~/.config/i3/sh/xrandr-layout.sh
export WORKFLOW_BASE=<WORKFLOW_BASE>
export PYTHONPATH="${PYTHONPATH}:<WORKFLOW_BASE>"

if [ -f /usr/local/src/alacritty/extra/completions/alacritty.bash ]; then
  source /usr/local/src/alacritty/extra/completions/alacritty.bash
fi

if command -v neofetch &>/dev/null; then
  neofetch
fi

git config --global pull.rebase true

export DOCKER_USER="$(id -u):$(id -g)"

LS_COLORS+=':ow=01;33'

export PRIVATE_KEY=$(base64 <~/.ssh/id_rsa)
export PUBLIC_KEY=$(base64 <~/.ssh/id_rsa.pub)

export PATH=$PATH:/opt/homebrew/bin
export PATH="$HOME/.cargo/bin:$PATH"
alias python=python3

if command -v direnv >/dev/null 2>&1; then
  eval "$(direnv hook bash)"
  # secure-dir.sh mounts over the current directory; re-enter it to see the files
  _secure_dir_reenter() { [ . -ef "$PWD" ] || builtin cd -- "$PWD" 2>/dev/null || true; }
  case "$PROMPT_COMMAND" in
    *_secure_dir_reenter*) ;;
    *) PROMPT_COMMAND="${PROMPT_COMMAND%;};_secure_dir_reenter" ;;
  esac
fi

if command -v fzf >/dev/null 2>&1; then
  eval "$(fzf --bash 2>/dev/null)" 2>/dev/null
fi

if command -v atuin >/dev/null 2>&1; then
  eval "$(atuin init bash 2>/dev/null)" 2>/dev/null
fi

# Prefer user-level npm global installs over older host-level binaries.
if [ -d "$HOME/.npm-global/bin" ]; then
  export PATH="$HOME/.npm-global/bin:$PATH"
fi
