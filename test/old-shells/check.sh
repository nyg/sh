#!/bin/sh
set -u

repo=/repo
work=$(mktemp -d)
passed=0
failed=0

step()
{
    name=$1
    shift
    printf '%-36s ' "$name"
    if "$@" > "$work/log" 2>&1
    then
        passed=$((passed + 1))
        echo ok
    else
        failed=$((failed + 1))
        echo FAILED
        sed 's/^/    /' "$work/log"
    fi
}

new_home()
{
    HOME=$(mktemp -d "$work/home.XXXXXX")
    export HOME
}

checksums()
{
    find "$@" -exec md5sum {} + | cut -d ' ' -f 1 | sort
}

copies_every_file()
{
    new_home
    echo mine > "$HOME/linked"
    ln -s linked "$HOME/.bashrc"
    "$1" $repo/copy-config.sh || return 1
    (cd $repo/recipes && checksums sh bash zsh aliases vim -type f ! -name '*.yaml' ! -name '*omarchy' ! -name uwsm-env ! -name 10-brew.sh) > "$work/recipes"
    checksums "$HOME" -type f ! -name linked ! -path '*/sh/backup/*' | diff "$work/recipes" -
}

keeps_the_previous_file()
{
    test ! -h "$HOME/.bashrc" && grep -x mine "$HOME/linked" && grep -x mine "$HOME/.local/state/sh/backup/.bashrc"
}

copies_nothing_twice()
{
    "$1" $repo/copy-config.sh > "$work/again" && diff /dev/null "$work/again"
}

copies_one_recipe()
{
    new_home
    "$1" $repo/copy-config.sh vim && test -f "$HOME/.profile" && test -f "$HOME/.config/vim/vimrc" && test ! -e "$HOME/.bashrc"
}

refuses_an_unknown_recipe()
{
    new_home
    ! "$1" $repo/copy-config.sh vim git && test -z "$(ls -A "$HOME")"
}

in_terminal()
{
    script -qec "env -i HOME=$HOME USER=user TERM=xterm-color PATH=$work/bin $*" /dev/null < /dev/null | tr -d '\r'
}

opens_without_a_message()
{
    in_terminal "/opt/$1/bin/${1%%-*} -l -i -c '. $work/probe'" | sed 's/^alias //' | diff "$work/expected" -
}

shows_the_macos_version()
{
    echo 'print -P "$PROMPT"' > "$work/prompt"
    in_terminal "/opt/$1/bin/zsh -l -i -c '. $work/prompt'" > "$work/screen"
    cat "$work/screen"
    grep -x '[^ ][^ ]* 10\.5\.8 / % ' "$work/screen"
}

reads_the_vim_config()
{
    echo "/opt/$1/bin/vim -c 'redir! > $work/settings' -c 'silent echo &shiftwidth &backupdir' -c 'redir END' -c 'qa!'" > "$work/edit"
    in_terminal "/opt/bash-3.2/bin/bash -l $work/edit" > "$work/screen"
    ! grep -aoE 'E[0-9]+: .*' "$work/screen" && cat "$work/settings" && grep -q "^4 $HOME/.cache/vim" "$work/settings"
}

# The tools of an old Mac: uname says Darwin, and diff has no --color.
mkdir "$work/bin"
for tool in basename cat chmod clear dirname env getent grep id ls mkdir mv rm sed touch tty
do
    ln -s "$(command -v $tool)" "$work/bin/$tool"
done
printf '#!/bin/sh\necho Darwin\n' > "$work/bin/uname"
printf '#!/bin/sh\nexit 2\n' > "$work/bin/diff"
printf '#!/bin/sh\necho 10.5.8\n' > "$work/bin/sw_vers"
chmod +x "$work/bin/uname" "$work/bin/diff" "$work/bin/sw_vers"

cat > "$work/probe" <<'EOF'
echo $EDITOR
alias l
alias | grep -E '^(alias )?(cat|diff|md5|mvn)='
EOF
printf "vim\nl='ls -FAGlh'\n" > "$work/expected"

for bash in bash-2.05b bash-3.2
do
    mkdir "$work/$bash"
    ln -s /opt/$bash/bin/bash "$work/$bash/sh"
    step "$bash copies every file" copies_every_file "$work/$bash/sh"
    step "$bash keeps the previous file" keeps_the_previous_file
    step "$bash copies nothing twice" copies_nothing_twice "$work/$bash/sh"
    step "$bash copies one recipe" copies_one_recipe "$work/$bash/sh"
    step "$bash refuses an unknown recipe" refuses_an_unknown_recipe "$work/$bash/sh"
done

new_home
sh $repo/copy-config.sh > /dev/null
for shell in bash-2.05b bash-3.2 zsh-4.2.3 zsh-4.3.4 zsh-4.3.11 zsh-5.0.2 zsh-5.0.8 zsh-5.2
do
    step "$shell opens without a message" opens_without_a_message $shell
done
for vim in vim-6.2 vim-7.0
do
    step "$vim reads the config" reads_the_vim_config $vim
done
for zsh in zsh-4.2.3 zsh-4.3.4 zsh-4.3.11 zsh-5.0.2 zsh-5.0.8 zsh-5.2
do
    step "$zsh shows the macOS version" shows_the_macos_version $zsh
done

echo
echo "$passed passed, $failed failed"
[ $failed -eq 0 ]
