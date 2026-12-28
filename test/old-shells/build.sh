#!/bin/sh
set -eu

# This probe of bash 2.05b never ends with a 64-bit time_t.
export ac_cv_func_working_mktime=yes
export CFLAGS="-O1 -std=gnu89 -fcommon -w"

build()
{
    name=$1
    url=$2
    checksum=$3
    shift 3
    archive=/tmp/${url##*/}
    curl -fsSL -o "$archive" "$url"
    echo "$checksum  $archive" | sha256sum -c --quiet
    mkdir "/tmp/$name"
    tar -xf "$archive" -C "/tmp/$name" --strip-components 1
    cd "/tmp/$name"
    find . -name config.guess -exec cp /usr/share/misc/config.guess {} \;
    find . -name config.sub -exec cp /usr/share/misc/config.sub {} \;
    ./configure --prefix="/opt/$name" "$@" < /dev/null
    make < /dev/null
    make install.bin install.modules install.fns < /dev/null || make install < /dev/null
}

start()
{
    build "$@" > "/tmp/$1.log" 2>&1 &
    jobs="${jobs:-} $1:$!"
}

gnu=https://ftp.gnu.org/gnu/bash
zsh=https://www.zsh.org/pub/old
vim=https://ftp.nluug.nl/pub/vim/unix

start bash-2.05b $gnu/bash-2.05b.tar.gz ba03d412998cc54bd0b0f2d6c32100967d3137098affdc2d32e6e7c11b163fe4 --without-bash-malloc
start bash-3.2 $gnu/bash-3.2.57.tar.gz 3fa9daf85ebf35068f090ce51283ddeeb3c75eb5bc70b1a4a7cb05868bfe06a4 --without-bash-malloc
start zsh-4.2.3 $zsh/zsh-4.2.3.tar.gz 56d748fd1f18cb1672eaad72784b914324ef51eceb0977bfcf10adfefb21711e --with-tcsetpgrp
start zsh-4.3.4 $zsh/zsh-4.3.4.tar.gz 3f11f6ad65eca5dfb67e0b90031a0651803bb2c74f1059457a7203521283d4e9 --with-tcsetpgrp
start zsh-4.3.11 $zsh/zsh-4.3.11.tar.gz 62a5a50413ace3ff7cc011c15d51d146b69b93752ebab095925df8a4f36057c8 --with-tcsetpgrp
start zsh-5.0.2 $zsh/zsh-5.0.2.tar.gz adc0c7881532419797713b7c503bcc5674c88f93a191e26f700b42c11a1a816e --with-tcsetpgrp
start zsh-5.0.8 $zsh/zsh-5.0.8.tar.gz f57271ecf503df403db515916626de5d658d9f9e2c3b6d4da650544251ec080b --with-tcsetpgrp
start zsh-5.2 $zsh/zsh-5.2.tar.gz fa924c534c6633c219dcffdcd7da9399dabfb63347f88ce6ddcd5bb441215937 --with-tcsetpgrp
start vim-6.2 $vim/vim-6.2.tar.bz2 0619ddfa76f3856461f8d61b070a9da792ed587629f2b5718212ddb0c184fa70 --with-tlib=ncurses --disable-gui --without-x
start vim-7.0 $vim/vim-7.0.tar.bz2 494e27bd169d333917c0febcace466f89d119f71961e8959022fc6eab89764fc --with-tlib=ncurses --disable-gui --without-x

failed=0
for job in $jobs
do
    if ! wait "${job#*:}"
    then
        failed=1
        echo "${job%:*} was not built:"
        tail -n 20 "/tmp/${job%:*}.log"
    fi
done
exit $failed
