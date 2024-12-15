_ime() {
  local cur=${COMP_WORDS[COMP_CWORD]}
  COMPREPLY=( $(nvim -ll sime.lua t "${cur}") )
}

complete -o default -F _ime -D
