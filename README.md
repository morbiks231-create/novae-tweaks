# Novae Tweaks

Личный профиль **morbiks231-create** для Novae, Hyprland и Caelestia. Патчи применяются к конкретным версиям исходников. Сборка выполняется локально. Личные обои, история, координаты погоды, ключи, журналы и готовые библиотеки в Git не входят.

## Состав

| Файл | Что меняется |
| --- | --- |
| [panel.patch](patches/panel.patch) | При появлении плеера скрывается заголовок окна. Уведомление клавиатуры получает прозрачный фон из палитры оболочки. |
| [melt.patch](patches/melt.patch) | Super + Q запускает распад снимка окна за 580 мс. Тайлы перестраиваются после анимации. Потёки переходят в цвет активной рамки. |
| [hypr.patch](patches/hypr.patch) | Запуск плагина и оболочки, горячие клавиши перезапуска и восстановление обычного закрытия при отсутствии плагина. |
| [wallpapers.patch](patches/wallpapers.patch) | Fit, Crop и Stretch для отдельных обоев, изменения кэша и обработки текстур, приостановка ротации при работе CaptureGuard. |
| [home](home) | Нижняя панель, виджеты, прозрачность, русская локализация, US/RU по Alt + Shift, ввод, запуск через systemd, обработка DP-1, Qt Quick для разных частот и аппаратное декодирование NVIDIA. |
| [optional](optional) | Замена обоев при захвате и отдельный supervisor Hyprland. Подключаются вручную. |

## Совместимость

Проверенная система использует Arch Linux, Wayland, NVIDIA, Qt 6, Quickshell и Hyprland **0.57.2** с коммитом `11cbc6c577b84ffb1edf4df3fc5b6128c3ae6947`. Плагин привязан к ABI. При другом коммите сборка и автозагрузка плагина блокируются. Пересборка после обновления требует проверки API и правки обеих проверок версии в prepare.sh и novae-melt-start.

Базовые проекты и их лицензии доступны по ссылкам. В этом репозитории лежат изменения к ним.

- [Novae Shell](https://github.com/novae-dots/shell/tree/80693f8a3012fd6c71a263655d4168ba18c9b407)
- [Novae Dotfiles](https://github.com/novae-dots/dotfiles/tree/10a1334eb36ecf858ea56f0095ff96980646e591)
- [3LA-Plugins](https://github.com/ne0tt/3LA-Plugins/tree/3374a4638d0e3f9d1406f7f45fffc61207f6b266)

## Установка

Сначала установите базовую среду из Novae Dotfiles указанной версии, включая CLI, зависимости сборки и совместимый Quickshell. Понадобятся git, patch, bash, Python 3.10+, jq, make, CMake, Ninja, GCC с C++26, pkg-config, Qt6Gui, заголовки Hyprland, pixman и libdrm. Для приложений профиля нужны Zen Browser из Flatpak, Dolphin, GNOME Text Editor и Resources. Их можно заменить в hypr-vars.lua и config.json.

### 1. Подготовка

Запускайте от обычного пользователя. Команды рассчитаны на Bash. Укажите новый каталог для каждой сборки.

```bash
gh repo clone morbiks231-create/novae-tweaks
cd novae-tweaks
stage="$HOME/novae-build-$(date +%Y%m%d-%H%M%S)"
./prepare.sh "$stage"
echo "$stage"
```

Скрипт получает три закреплённые ревизии, применяет патчи и собирает 3LA-GlitchClose, библиотеку Qt и supervisor. Для локальных Git-репозиториев можно задать SHELL_SRC, DOTS_SRC и PLUGIN_SRC. Сохраните путь stage для следующих шагов.

### 2. Установка системной оболочки с правками обоев

Если эта версия с патчем обоев уже установлена, пропустите сборку. Установка меняет системные файлы. Перед ней сделайте снимок системы или сохраните прежнюю сборку для отката. Выполняйте из каталога novae-tweaks.

```bash
cmake -S "$stage/shell" -B "$stage/shell/build" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/ -DDISTRIBUTOR=novae
cmake --build "$stage/shell/build" --parallel 4
sudo cmake --install "$stage/shell/build"
python3 panel.py "$stage/profile/.config/quickshell/caelestia"
```

Команда panel.py нужна даже при пропуске сборки. Она создаёт пользовательскую копию точки входа и двух компонентов. Остальные файлы подключены ссылками на /etc/xdg/quickshell/caelestia. При конфликте патча проверьте версию установленной оболочки.

### 3. Настройка оборудования

Проверьте `hyprctl monitors` до выхода. Профиль рассчитан на **DP-1 1920×1080 144 Гц и HDMI-A-1 справа**. При старте DP-1 временно выключается и включается для обхода ошибки NVIDIA. На другом оборудовании адаптируйте файлы в stage/profile до установки. В частности, проверьте .config/caelestia/hypr-user.lua, .local/bin/qs, .local/bin/caelestia-shell-run и .config/systemd/user/caelestia-shell.service.d/hwdec.conf. Настройки клавиш, программ, прозрачности и таймеров сна находятся в каталоге .config/caelestia.

### 4. Применение профиля

Выйдите из Hyprland. Войдите в TTY своим пользователем, перейдите в каталог клона и снова задайте stage равным пути из шага 1. Скрипт заменяет файлы из списка paths в profile.py, включая настройки оболочки и каталог пользовательской копии Quickshell целиком. Сначала он создаёт резервную копию. Храните её вне репозитория.

```bash
backup="$HOME/novae-backup-$(date +%Y%m%d-%H%M%S)"
echo "$backup"
python3 profile.py install "$backup" --profile "$stage/profile"
systemctl --user daemon-reload
systemctl --user enable caelestia-shell.service
```

После входа проверьте приоритет ~/.local/bin в PATH, выберите обои и настройте погоду. Папки с личной медиатекой не переносятся.

## Проверка после входа и перезагрузки

Выполните `./check.sh` из терминала Hyprland. Скрипт проверяет службу, путь активной оболочки, ссылки, обе правки QML, автозапуск и параметры загруженного плагина. Последней командой выводятся предупреждения Hyprland, их нужно просмотреть отдельно. На исходной системе есть прежнее предупреждение о дублирующемся жесте четырьмя пальцами вниз.

1. Откройте два тестовых окна на пустом рабочем столе. Нажмите Super + Q. Второе окно должно расшириться после распада первого. Кнопка закрытия приложения может обойти эффект. Диалог сохранения появится с задержкой анимации.
2. При смене трека проверьте, что название окна возвращается после исчезновения плеера. Нажмите Alt + Shift. Прозрачность уведомления зависит от доступности размытия и настроек темы.
3. Перезапустите оболочку через `systemctl --user restart caelestia-shell.service` и повторите проверку. Для диагностики используйте `journalctl --user -u caelestia-shell.service -b`, `hyprctl plugin list` и `hyprctl configerrors`.

При обновлении Novae сравните новые файлы с патчами. Обновление dotfiles может перезаписать execs.lua и keybinds.lua. Для обновления локальной копии заново выполните panel.py в новый каталог и сравните его с текущим. При обновлении Qt проверьте совместимость qsg_fix.cpp с новой версией.

## Дополнительные модули

**CaptureGuard** использует PipeWire, pw-mon и pw-dump. Укажите существующий локальный файл обоев в формате systemd EnvironmentFile, без подстановки переменных.

```bash
install -Dm755 optional/captureguard.py ~/.local/bin/captureguard.py
install -Dm644 optional/caelestia-captureguard.service ~/.config/systemd/user/caelestia-captureguard.service
printf 'CAPTURE_WALLPAPER="%s"\n' "$HOME/Pictures/capture.png" > ~/.config/caelestia/captureguard.env
test -f "$HOME/Pictures/capture.png" && systemctl --user daemon-reload && systemctl --user enable --now caelestia-captureguard.service
```

Сервис реагирует на события захвата с задержкой. Не используйте его для защиты конфиденциальных данных.

**Supervisor** собран в `$stage/start-hyprland`. Для отдельного пункта входа установите его через `sudo install -Dm755 "$stage/start-hyprland" /usr/local/bin/novae-start-hyprland`. Создайте отдельную копию /usr/share/wayland-sessions/hyprland.desktop под именем novae-watchdog.desktop и задайте Name=Novae Watchdog и Exec=/usr/local/bin/novae-start-hyprland. Штатная сессия остаётся доступной. Используйте только с проверенной версией Hyprland.

## Откат

Выйдите в TTY, верните переменной backup сохранённый путь. Если служба до установки была отключена, сначала выполните `systemctl --user disable --now caelestia-shell.service`. Отключите CaptureGuard, если включали его отдельно.

```bash
python3 profile.py restore "$backup"
systemctl --user daemon-reload
```

Восстановление заменит текущие версии файлов резервными. Изменения, внесённые после установки, сохраните отдельно. Для системной части верните снимок или переустановите прежнюю сборку Novae, для supervisor выберите штатную сессию. Вспомогательные модули и системные файлы не входят в пользовательскую копию.
