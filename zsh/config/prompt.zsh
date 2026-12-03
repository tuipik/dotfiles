[[ $ZSH_THEME == gnzh ]] || return 0

# Let Zsh measure the expanded first line, including Git info and wide glyphs.
# Each conditional adds spaces only if the clock and a margin still fit.
_gnzh_clock_padding() {
    local -i width=$COLUMNS step=1
    local spaces
    while (( step * 2 < width )); do
        (( step *= 2 ))
    done
    while (( step > 0 )); do
        spaces=${(l:$step:: :)''}
        print -rn -- "%-$((step + 11))(l.$spaces.)"
        (( step /= 2 ))
    done
}

# The clock takes ten columns. Omit it when the first line is already full.
if [[ $PROMPT == *$'\n'* && $PROMPT != *'_gnzh_clock_padding'* ]]; then
    first_line=${PROMPT%%$'\n'*}
    PROMPT=$first_line'%-12(l.$(_gnzh_clock_padding)[%D{%H:%M:%S}].)'${PROMPT#"$first_line"}
    unset first_line
fi

# Refresh the timestamp when the command is submitted after sitting idle.
_gnzh_stamp_command() {
    [[ -z $BUFFER ]] || zle reset-prompt
}
autoload -Uz add-zle-hook-widget
add-zle-hook-widget line-finish _gnzh_stamp_command
