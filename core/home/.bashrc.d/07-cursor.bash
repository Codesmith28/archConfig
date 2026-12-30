# ~/.bashrc.d/07-cursor.bash - Set terminal cursor to a steady bar (DECSCUSR 6)

_set_bar_cursor() {
    if [ -t 1 ] && [ "${TERM:-}" != "dumb" ]; then
        printf '\033[6 q'
    fi
}

if [ -n "${BASH_VERSION:-}" ]; then
    _set_bar_cursor
    if [[ "$(declare -p PROMPT_COMMAND 2>/dev/null)" == "declare -a "* ]]; then
        case " ${PROMPT_COMMAND[*]} " in
            *" _set_bar_cursor "*) ;;
            *) PROMPT_COMMAND+=("_set_bar_cursor") ;;
        esac
    elif [ -n "${PROMPT_COMMAND:-}" ]; then
        case ";${PROMPT_COMMAND};" in
            *";_set_bar_cursor;"*|*"; _set_bar_cursor;"*) ;;
            *)
                _cursor_pc="${PROMPT_COMMAND%"${PROMPT_COMMAND##*[![:space:]]}"}"
                _cursor_pc="${_cursor_pc%;}"
                PROMPT_COMMAND="${_cursor_pc}; _set_bar_cursor"
                unset _cursor_pc
                ;;
        esac
    else
        PROMPT_COMMAND="_set_bar_cursor"
    fi
elif [ -n "${ZSH_VERSION:-}" ]; then
    _set_bar_cursor
    autoload -Uz add-zsh-hook
    add-zsh-hook precmd _set_bar_cursor
fi
