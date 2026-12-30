# Kordon v2.27.3

**A release on top of [v2.27.2](https://github.com/moseszz007/Kordon/releases/tag/v2.27.2): MagicDNS for a built-in list of 354 service domains, with an editable DNS address in Settings.**

**Выпуск поверх [v2.27.2](https://github.com/moseszz007/Kordon/releases/tag/v2.27.2): MagicDNS для встроенного списка из 354 доменов сервисов с возможностью сменить DNS-адрес в Настройках.**

<details open>
<summary><h2>English</h2></summary>

## New

- **MagicDNS for selected sites.** DNS queries for a built-in list of 354 service domains (AI services, Google/Gemini, Cursor, JetBrains, Slack, Spotify, Xbox, etc.) are resolved through the `magicdns` DNS server. The default is `https://dns.magicdns.ru/dns-query` (DoH). Other domains keep using the existing DNS setup — the default DNS servers are unchanged.
- **Editable DNS address.** In **Settings → System → DNS for selected sites (DoH URL)** you can enter another DNS address (`https`, `tls`, `quic`, `udp` or `tcp`; empty = default). The new address is applied after **Restart VPN**. An invalid address falls back to the default magicdns URL.

## Install

```bash
adb install -r Kordon-v2.27.3-arm64-v8a.apk
```

No uninstall is needed: the update keeps your settings. The settings are migrated automatically.

</details>

<details open>
<summary><h2>Русский</h2></summary>

## Новое

- **MagicDNS для выбранных сайтов.** DNS-запросы для встроенного списка из 354 доменов сервисов (AI-сервисы, Google/Gemini, Cursor, JetBrains, Slack, Spotify, Xbox и другие) идут через DNS-сервер `magicdns`. По умолчанию это `https://dns.magicdns.ru/dns-query` (DoH). Остальные домены используют прежние DNS-настройки — стандартный список DNS-серверов не менялся.
- **Изменяемый DNS-адрес.** В **Настройки → Система → DNS для выбранных сайтов (DoH URL)** можно указать другой DNS-адрес (`https`, `tls`, `quic`, `udp` или `tcp`; пусто = по умолчанию). Новый адрес применяется после **перезапуска VPN**. Неверный адрес заменяется стандартным адресом magicdns.

## Установка

```bash
adb install -r Kordon-v2.27.3-arm64-v8a.apk
```

Удалять старую версию не нужно: обновление сохраняет настройки. Настройки переносятся автоматически.

</details>

---

Previous release / Предыдущий релиз: [v2.27.2](https://github.com/moseszz007/Kordon/releases/tag/v2.27.2).
