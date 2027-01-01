# Kordon v2.27.5

**A release on top of [v2.27.4](https://github.com/moseszz007/Kordon/releases/tag/v2.27.4): Auto VPN by Wi-Fi now keeps a persistent foreground notification and helps disable battery optimization so the system does not stop the automation in the background.**

**Выпуск поверх [v2.27.4](https://github.com/moseszz007/Kordon/releases/tag/v2.27.4): автопереключение VPN по Wi-Fi теперь держит постоянное foreground-уведомление и помогает отключить оптимизацию батареи, чтобы система не останавливала автоматизацию в фоне.**

<details open>
<summary><h2>English</h2></summary>

## New

- **Persistent notification for Auto VPN by Wi-Fi.** While the automation is on, Kordon keeps a low-priority foreground-service notification (Android 14+ typed `specialUse` start), so the system treats the service as active and does not stop it in the background.
- **Background restrictions card.** If battery optimization is still on for Kordon, **Settings → Automation → Auto VPN by Wi-Fi** shows a card with **Disable battery optimization** and **App settings** buttons (for OEM autostart/background permissions). The state is refreshed when you return to the app.

## Install

```bash
adb install -r Kordon-v2.27.5-arm64-v8a.apk
```

No uninstall is needed: the update keeps your settings. The settings are migrated automatically.

</details>

<details open>
<summary><h2>Русский</h2></summary>

## Новое

- **Постоянное уведомление для автопереключения VPN по Wi-Fi.** Пока автоматизация включена, Kordon держит низкоприоритетное уведомление foreground-сервиса (на Android 14+ запуск с типом `specialUse`), поэтому система считает сервис активным и не останавливает его в фоне.
- **Карточка фоновых ограничений.** Если для Kordon всё ещё включена оптимизация батареи, в **Настройки → Автоматизация → Автовключение VPN по Wi-Fi** появляется карточка с кнопками **«Отключить оптимизацию батареи»** и **«Настройки приложения»** (для автозапуска и фоновых разрешений на прошивках Xiaomi/Huawei/Samsung и т.п.). Статус обновляется при возврате в приложение.

## Установка

```bash
adb install -r Kordon-v2.27.5-arm64-v8a.apk
```

Удалять старую версию не нужно: обновление сохраняет настройки. Настройки переносятся автоматически.

</details>

---

Previous release / Предыдущий релиз: [v2.27.4](https://github.com/moseszz007/Kordon/releases/tag/v2.27.4).
