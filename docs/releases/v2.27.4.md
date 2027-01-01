# Kordon v2.27.4

**A release on top of [v2.27.3](https://github.com/moseszz007/Kordon/releases/tag/v2.27.3): built-in Auto VPN by Wi-Fi — Kordon turns off on your home Wi-Fi and turns on automatically on any other Wi-Fi or mobile data.**

**Выпуск поверх [v2.27.3](https://github.com/moseszz007/Kordon/releases/tag/v2.27.3): встроенное автопереключение VPN по Wi-Fi — Kordon отключается в домашней сети Wi-Fi и автоматически включается в любой другой сети Wi-Fi или в мобильных данных.**

<details open>
<summary><h2>English</h2></summary>

## New

- **Auto VPN by Wi-Fi.** In **Settings → Automation → Auto VPN by Wi-Fi** turn on **Auto-switch by Wi-Fi** and add your home Wi-Fi networks (**Add current Wi-Fi** or **Add manually**). When the phone is connected to one of those networks, Kordon disconnects; when it connects to any other Wi-Fi or to mobile data, Kordon turns on automatically. A small low-priority notification is shown while the automation is on.
- Reading the current Wi-Fi name needs the Wi-Fi permissions (precise/background location and Nearby Wi-Fi on Android 13+); the screen asks for them when you add a network or turn the automation on. The decision is made only when the connected network changes, so a manual Stop on the same network is not overridden. The VPN must be approved once in the app before automatic start can work.

## Install

```bash
adb install -r Kordon-v2.27.4-arm64-v8a.apk
```

No uninstall is needed: the update keeps your settings. The settings are migrated automatically.

</details>

<details open>
<summary><h2>Русский</h2></summary>

## Новое

- **Автовключение VPN по Wi-Fi.** В **Настройки → Автоматизация → Автовключение VPN по Wi-Fi** включите **Автопереключение по Wi-Fi** и добавьте домашние сети Wi-Fi (**Добавить текущий Wi-Fi** или **Добавить вручную**). Когда телефон подключён к одной из этих сетей, Kordon отключается; при подключении к любой другой сети Wi-Fi или к мобильным данным Kordon включается автоматически. Пока автоматизация включена, показывается небольшое низкоприоритетное уведомление.
- Для чтения имени Wi-Fi нужны разрешения (точная/фоновая геолокация и Nearby Wi-Fi на Android 13+); экран запросит их при добавлении сети или включении автоматизации. Решение принимается только при смене текущей сети, поэтому ручное отключение VPN в той же сети не перебивается. Перед автоматическим запуском VPN нужно один раз разрешить VPN в приложении.

## Установка

```bash
adb install -r Kordon-v2.27.4-arm64-v8a.apk
```

Удалять старую версию не нужно: обновление сохраняет настройки. Настройки переносятся автоматически.

</details>

---

Previous release / Предыдущий релиз: [v2.27.3](https://github.com/moseszz007/Kordon/releases/tag/v2.27.3).
