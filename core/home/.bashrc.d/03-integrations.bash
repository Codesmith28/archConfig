# ~/.bashrc.d/03-integrations.bash - Shell completions and third-party tools

# ------------------------------------------------------------------------------
# Programmable Completion
# ------------------------------------------------------------------------------
if [ -n "$BASH_VERSION" ] && ! shopt -oq posix; then
    if [ -f /usr/share/bash-completion/bash_completion ]; then
        . /usr/share/bash-completion/bash_completion
    elif [ -f /etc/bash_completion ]; then
        . /etc/bash_completion
    elif [ -f /opt/homebrew/etc/profile.d/bash_completion.sh ]; then
        . /opt/homebrew/etc/profile.d/bash_completion.sh
    elif [ -f /usr/local/etc/profile.d/bash_completion.sh ]; then
        . /usr/local/etc/profile.d/bash_completion.sh
    fi
fi

# ------------------------------------------------------------------------------
# Starship Prompt
# ------------------------------------------------------------------------------
if [ -n "$BASH_VERSION" ] && command -v starship >/dev/null 2>&1; then
    eval "$(starship init bash)"
fi

# ------------------------------------------------------------------------------
# FZF (Fuzzy Finder)
# ------------------------------------------------------------------------------
if command -v fzf >/dev/null 2>&1; then
    export FZF_DEFAULT_OPTS='--height 40% --layout=reverse --border --inline-info'
fi

if [ -n "$BASH_VERSION" ]; then
    [ -f "$HOME/.fzf.bash" ] && . "$HOME/.fzf.bash"
fi

# ------------------------------------------------------------------------------
# Zoxide (Smart directory jumping)
# ------------------------------------------------------------------------------
if command -v zoxide >/dev/null 2>&1; then
    export _ZO_DOCTOR=0
    if [ -n "$ZSH_VERSION" ]; then
        eval "$(zoxide init zsh)"
    else
        eval "$(zoxide init bash)"
    fi

    # Transparently integrate zoxide into cd across all machines and zoxide versions:
    # 1. Existing paths (e.g. cd .., cd /tmp, cd relative/dir) use fast builtin cd directly
    # 2. Non-path keywords (e.g. cd myrepo) jump via zoxide
    cd() {
        if [ "$#" -eq 0 ]; then
            builtin cd
        elif [ "$#" -eq 1 ] && [ "$1" = '-' ]; then
            builtin cd -
        elif [ "$#" -eq 1 ] && [ -d "$1" ]; then
            builtin cd -- "$1"
        else
            z "$@" || builtin cd "$@"
        fi
    }
    alias cdi='zi'
fi

# ------------------------------------------------------------------------------
# uv / uvx (Astral Python package & project manager)
# ------------------------------------------------------------------------------
if [ -n "$BASH_VERSION" ] && ! shopt -oq posix; then
    _uv_comp_dir="${XDG_CACHE_HOME:-$HOME/.cache}/archconfig/completions"
    for _uv_cmd in uv uvx; do
        _uv_bin="$(type -P "$_uv_cmd" 2>/dev/null || true)"
        [ -n "$_uv_bin" ] || continue
        _uv_comp="$_uv_comp_dir/${_uv_cmd}.bash"
        if [ ! -s "$_uv_comp" ] || [ "$_uv_bin" -nt "$_uv_comp" ]; then
            mkdir -p "$_uv_comp_dir" 2>/dev/null || true
            if [ "$_uv_cmd" = "uv" ]; then
                uv generate-shell-completion bash
            else
                uvx --generate-shell-completion bash
            fi >| "$_uv_comp.tmp" 2>/dev/null
            if [ -s "$_uv_comp.tmp" ]; then
                mv -f "$_uv_comp.tmp" "$_uv_comp"
            else
                rm -f "$_uv_comp.tmp"
            fi
        fi
        if [ -s "$_uv_comp" ]; then
            . "$_uv_comp"
        fi
    done
    unset _uv_comp_dir _uv_cmd _uv_bin _uv_comp
fi
