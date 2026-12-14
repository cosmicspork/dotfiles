# Bazzite-specific shell customizations live here.

# Must match Environment=LLAMA_CACHE in llama-server.service. Without it an
# interactive `llama-server -hf` falls back to ~/.cache/huggingface/hub, and the
# router -- which only reads this path -- never sees the model that was pulled.
export LLAMA_CACHE="$HOME/.cache/llama.cpp"

# rustup is keg-only, so its cargo/rustc proxies are not symlinked into the brew
# prefix; put the keg bin on PATH directly, as 30-macos.zsh does. Without it the
# host has rustup but no cargo, and every Rust repo falls back to a container.
if [ -d /home/linuxbrew/.linuxbrew/opt/rustup/bin ]; then
  case ":$PATH:" in
    *":/home/linuxbrew/.linuxbrew/opt/rustup/bin:"*) ;;
    *) export PATH="/home/linuxbrew/.linuxbrew/opt/rustup/bin:$PATH" ;;
  esac
fi

# Kept in sync with the same block in .bashrc.d/30-bazzite.bash.
# php@8.5 is keg-only. Brew's composer still pulls in the latest `php` as a
# dependency, so put the 8.5 keg ahead of the brew prefix to keep that one off
# PATH.
for _php_dir in /home/linuxbrew/.linuxbrew/opt/php@8.5/sbin /home/linuxbrew/.linuxbrew/opt/php@8.5/bin; do
  if [ -d "$_php_dir" ]; then
    case ":$PATH:" in
      *":$_php_dir:"*) ;;
      *) export PATH="$_php_dir:$PATH" ;;
    esac
  fi
done
unset _php_dir
