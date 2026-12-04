# Dotfiles

Configurações compartilhadas de `zsh` e Starship, organizadas por sistema operacional e perfil (pessoal ou trabalho).

## Estrutura

- `zsh/.zshrc`: base comum e carregamento das configurações específicas.
- `zsh/os/`: configurações de Linux e macOS.
- `zsh/profile/`: configurações de trabalho ou pessoais compartilhadas entre sistemas.
- `zsh/combo/`: configurações específicas da combinação de sistema e perfil.
- `bin/`: comandos de terminal independentes, escritos em Bash.
- `starship/starship.toml`: prompt único para Linux, macOS e Windows.
- `zsh/zshrc.local.example`: exemplo de configuração pessoal local.

## Instalação

No Linux ou macOS, execute:

```sh
bash install.sh --profile personal
```

Use `--profile work` para o perfil de trabalho. O instalador cria links para `~/.zshrc` e `~/.config/starship.toml`, instala os comandos de `bin/` em `~/.local/bin`, salva o perfil em `~/.config/dotfiles/profile` e cria backups com data/hora se os destinos já existirem. Também é possível alterar o perfil editando esse arquivo ou definindo `DOTFILES_PROFILE` no ambiente. Para testar o instalador em um diretório isolado sem tocar no home atual, defina `DOTFILES_INSTALL_HOME`.

Os comandos instalados são `cdz`, `kns`, `kctx`, `aws-login` e `namespace`. O `kctx` descobre clusters EKS em todos os profiles/regiões da AWS CLI, permite escolher um via `fzf` e grava os contextos no kubeconfig isolado `~/.kube/kctx/config`.

Use `kctx [filtro]` para abrir a lista (por exemplo, `kctx prod`); com um único resultado correspondente, a conexão é automática. `kctx --refresh` força uma nova busca e `kctx --help` mostra as opções disponíveis. A lista é armazenada em `~/.kube/kctx/clusters.tsv` por 24 horas por padrão; ajuste a validade com `KCTX_CACHE_TTL` (em horas). Defina `KCTX_REGIONS="us-east-1 sa-east-1"` para limitar as regiões e pular a descoberta automática; após mudar essa variável, rode `kctx --refresh`.

O `.zshrc` acrescenta `~/.kube/kctx/config` ao `KUBECONFIG` sem duplicar a entrada, então o contexto escolhido também fica disponível para `kubectl`, `kns`, `namespace`, `k9s` e Starship sem `export` manual. Para instalar/atualizar somente os comandos, execute `bash install-bin.sh`; para removê-los, execute `bash install-bin.sh --uninstall`. A desinstalação remove apenas links que ainda apontem para os scripts deste repositório, e o instalador também remove links de scripts que foram apagados de `bin/` (como o antigo `old_kctx`). Se `~/.local/bin` ainda não estiver no `PATH`, adicione-o à configuração do shell.

No Windows, execute `install.ps1` no PowerShell. Ele instala somente a configuração Starship em `%USERPROFILE%\.config\starship.toml`, usando link simbólico quando disponível e cópia como alternativa.

## Configuração local e segurança

Segredos e aliases locais devem ficar em `~/.zshrc.local`, que é carregado ao final da configuração e não deve ser commitado. Use `zsh/zshrc.local.example` como referência. Prefira chaves SSH ou mecanismos de autenticação seguros em vez de senhas em aliases. Credenciais que já tenham sido armazenadas em texto puro devem ser trocadas.

O perfil de trabalho carrega o arquivo opcional `~/.local/share/itau-xp9-env.sh`. Para habilitar o proxy, execute `proxy-on` e informe usuário/senha; `ITAU_PROXY_USERNAME` pode definir o usuário sem gravá-lo neste repositório. Use `proxy-off` para limpar as variáveis do proxy.
