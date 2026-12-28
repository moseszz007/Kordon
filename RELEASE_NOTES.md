# Kordon v2.27.1

**A release on top of [v2.27.0-hotfix6](https://github.com/moseszz007/Kordon/releases/tag/v2.27.0-hotfix6): the app is now Kordon in the interface, the Android app name and the docs, and WarpScout can add all working MASQUE H2 configurations found by SNI to your servers and switch to them automatically.**

**Релиз поверх [v2.27.0-hotfix6](https://github.com/moseszz007/Kordon/releases/tag/v2.27.0-hotfix6): приложение теперь Kordon в интерфейсе, в названии Android-приложения и в документации, а WarpScout умеет добавлять в серверы все рабочие конфигурации MASQUE H2, найденные по SNI, и автоматически на них переключаться.**

<details open>
<summary><h2>🇬🇧 English</h2></summary>

## ✨ New

- **WarpScout: MASQUE H2 by SNI — add all working configurations at once.**
  In the SNI scan results, **Add all working to servers** takes every SNI that
  reached Cloudflare WARP, requests a MASQUE H2 configuration for it, names the
  server `Kordon <SNI>` (with ` 2`, ` 3`… when the name is taken) and puts the
  servers into a new `WarpScout` folder with auto-select. The configuration is
  rebuilt at once; if the VPN is on, the app switches to the `WarpScout` group.
  Duplicates are skipped.

- **WarpScout: add automatically after a scan.** The switch in the SNI form
  makes the app add working SNIs to the servers as soon as a scan finishes. The
  choice is remembered between runs.

## 🎨 Changed

- **Kordon in the interface, the Android app name and the docs.** Launcher
  name, screens, notifications, localization (en/ru/zh), README files, in-app
  links to the repository (`github.com/moseszz007/Kordon`), F-Droid and Google
  Play listing and release pages now show Kordon. Technical names stay as they
  were for compatibility with subscriptions, backups and existing installs:
  `lxbox://` links, storage file names, Kotlin class names and the subscription
  User-Agent token.

- **Release files are named Kordon.** APKs are now
  `Kordon-v2.27.1-arm64-v8a.apk` and so on; the release title is
  `Kordon v2.27.1`. The update itself is unchanged - install over the existing
  version.

## 🐛 Fixed

- **Links to documentation and the repository** in the app, its tests and the
  release manifest point to `moseszz007/Kordon` instead of the old repository.

## 📦 Install

```bash
adb install -r Kordon-v2.27.1-arm64-v8a.apk
```

No uninstall needed - install over the existing one. Settings and subscriptions
are preserved.

</details>

<details open>
<summary><h2>🇷🇺 Русский</h2></summary>

## ✨ Новое

- **WarpScout: MASQUE H2 по SNI — добавление всех рабочих конфигураций
  сразу.** В результатах сканирования SNI кнопка **«Добавить все рабочие в
  серверы»** берёт каждый SNI, дошедший до Cloudflare WARP, запрашивает для
  него конфигурацию MASQUE H2, называет сервер `Kordon <SNI>` (с ` 2`, ` 3`…,
  если имя уже занято) и добавляет серверы в новую папку `WarpScout` с
  автовыбором. Конфигурация пересобирается сразу; если VPN включён, приложение
  переключается на группу `WarpScout`. Дубли не добавляются.

- **WarpScout: добавлять автоматически после сканирования.** Переключатель в
  форме SNI — приложение само добавляет рабочие SNI в серверы, как только
  сканирование завершилось. Выбор запоминается между запусками.

## 🎨 Изменено

- **Kordon в интерфейсе, в названии Android-приложения и в документации.**
  Название в лаунчере, экраны, уведомления, локализация (en/ru/zh), README,
  ссылки в приложении на репозиторий (`github.com/moseszz007/Kordon`), страницы
  в F-Droid и Google Play и страницы релизов теперь показывают Kordon.
  Технические имена оставлены прежними для совместимости с подписками,
  резервными копиями и существующими установками: ссылки `lxbox://`, имена
  файлов настроек, имена Kotlin-классов и токен User-Agent подписок.

- **Файлы релиза называются Kordon.** APK теперь
  `Kordon-v2.27.1-arm64-v8a.apk` и т. п.; заголовок релиза —
  `Kordon v2.27.1`. Само обновление не изменилось — ставится поверх
  существующей версии.

## 🐛 Исправлено

- **Ссылки на документацию и репозиторий** в приложении, тестах и манифесте
  релиза ведут на `moseszz007/Kordon` вместо старого репозитория.

## 📦 Установка

```bash
adb install -r Kordon-v2.27.1-arm64-v8a.apk
```

Без uninstall! Ставится поверх существующей установки. Настройки и подписки
сохраняются.

</details>

---

Previous release / Предыдущий релиз: [v2.27.0-hotfix6](https://github.com/moseszz007/Kordon/releases/tag/v2.27.0-hotfix6).
