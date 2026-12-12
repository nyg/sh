# Prints line which caused the error.
err_report()
{
    echo Error on line $(caller): \'$1\'
}

SH_DIR=$(cd "$(dirname "$0")/.." && pwd)

trap '[ $? -eq 0 ] || echo "$0 FAILED at line ${LINENO:-?}"' EXIT

# Checks if the given software is installed.
is_installed()
{
    which "$1" >/dev/null
}

# Checks the OS.
is_os()
{
    [ "$(uname)" = "$1" ]
}
