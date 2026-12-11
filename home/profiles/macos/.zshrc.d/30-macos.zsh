# rustup is keg-only on macOS, so its cargo/rustc proxies aren't symlinked into
# the brew prefix; put the keg bin on PATH directly. (~/.cargo/bin is handled in
# base 10-path.zsh.)
if [ -d /opt/homebrew/opt/rustup/bin ]; then
  case ":$PATH:" in
    *":/opt/homebrew/opt/rustup/bin:"*) ;;
    *) export PATH="/opt/homebrew/opt/rustup/bin:$PATH" ;;
  esac
fi

# php@8.4 is keg-only. Brew's composer still pulls in the latest `php` as a
# dependency, so put the 8.4 keg ahead of the brew prefix to keep that one off
# PATH.
for _php_dir in /opt/homebrew/opt/php@8.4/sbin /opt/homebrew/opt/php@8.4/bin; do
  if [ -d "$_php_dir" ]; then
    case ":$PATH:" in
      *":$_php_dir:"*) ;;
      *) export PATH="$_php_dir:$PATH" ;;
    esac
  fi
done
unset _php_dir
