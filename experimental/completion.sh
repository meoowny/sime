mytest() {
  local cur=${READLINE_POINT}
  local postfix=${READLINE_LINE:$cur}
  local line=${READLINE_LINE::$cur}
  if [[ ! ($line =~ "(") ]]; then
    return 1
  fi

  local input=${line##*\(}
  local command=${line%\(*}
  local result=( $(nvim -ll ./sime.lua t "${input}") )
  if [ ${#result[@]} == 1 ]; then
    READLINE_POINT=`expr $READLINE_POINT + ${#result} - 1 - ${#input}`
    READLINE_LINE="${command}${result}${postfix}"
  else
    echo -e "Candidates(${input}): ${result[*]}"
  fi
}

bind -x '"\C-x\C-v": mytest'
