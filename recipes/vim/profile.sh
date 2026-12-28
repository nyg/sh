export EDITOR=vim
export VISUAL=vim
# Neovim reads VIMINIT too, and then skips its own init.lua.
export VIMINIT='let $MYVIMRC="$XDG_CONFIG_HOME/vim/vimrc" | if has("nvim") && filereadable(stdpath("config")."/init.lua") | let $MYVIMRC=stdpath("config")."/init.lua" | endif | source $MYVIMRC'
