# Docker
alias dps='docker ps -a'
alias dcp='docker container prune -f'
alias dip='docker inspect --format='\''{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'\'''
alias dkk='docker kill'

# Docker compose
alias dcb='docker-compose build'
alias dcu='docker-compose up'
alias dcd='docker-compose down'
alias dcbu='dcb && dcu'
