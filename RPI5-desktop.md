##  Raspberry Pi 5 – Desktop

### Pre-Install

Set-up options with the Raspberry Pi Imager.

### Post-Install

1. Keyboard layout
   1. Model: Generic 105-key PC
   2. Layout: German (Switzerland)
   3. Variant: French (Switzerland)
2. Apt update / upgrade
3. Run `curl -fsSL https://raw.githubusercontent.com/nyg/sh/master/install.sh | sh` and select the recipes. The desktop apps installed in the first setup (VSCodium, Brave, Sublime Text, Postman, Typora, VisualVM, JetBrains Toolbox) had install scripts in the old layout, at the `old-layout` tag; none has a recipe yet.
4. Change launcher icons (folder, terminator, firefox).

### TODO

* mvn script
* keyboard arrow issues with different terminal
* location of .bashrc inputrc profile
* is profile sourced with zsh?
