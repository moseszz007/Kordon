# Kordon v2.27.2

**A release on top of [v2.27.1](https://github.com/moseszz007/Kordon/releases/tag/v2.27.1): WarpScout accepts your own SNI domains, and working SNI servers switch the Direction's «Auto» on and make it the selected server, so the app picks the working server by itself.**

**Релиз поверх [v2.27.1](https://github.com/moseszz007/Kordon/releases/tag/v2.27.1): WarpScout принимает свои SNI-домены, а рабочие SNI-серверы включают «Авто» у Направления и делают его выбранным — приложение само выбирает рабочий сервер.**

<details open>
<summary><h2>🇬🇧 English</h2></summary>

## ✨ New

- **WarpScout: your own SNI domains.** The SNI form has a field with a plus
  button: type any domain (a full URL with `https://` and a path is accepted
  and normalized), tap **+** and it becomes a chip for the check. Own domains
  are remembered with the rest of the form, can be ticked and unticked like
  the built-in ones, and removed with the ✕ on the chip. The form header is
  now **SNI domains**.

- **Auto-select after adding working SNIs.** Working SNI configurations are
  now added as regular servers `Kordon <SNI>` (with ` 2`, ` 3`… if the name is
  taken), so they take part in the Direction's auto-select. The Direction's
  **Auto** option is turned on if it was off and becomes the selected server:
  on Home the list shows **Auto** as the active server and the app picks the
  working server by itself (urltest). With the VPN on the switch happens live;
  with the VPN off **Auto** is applied when the tunnel starts.

## 🎨 Changed

- **The SNI form header** is now **SNI domains** instead of "Russian SNI
  domains": the list is not limited to the built-in domains any more.

## 📦 Install

```bash
adb install -r Kordon-v2.27.2-arm64-v8a.apk
```

No uninstall needed - install over the existing one. Settings and subscriptions
are preserved.

</details>

<details open>
<summary><h2>🇷🇺 Русский</h2></summary>

## ✨ Новое

- **WarpScout: свои SNI-домены.** В форме SNI появилось поле с кнопкой-плюсом:
  введите любой домен (полный адрес с `https://` и путём тоже принимается и
  нормализуется), нажмите **+** — домен станет чипом для проверки. Свои домены
  запоминаются вместе с остальной формой, их можно снимать и ставить галкой
  наравне со встроенными и удалять крестиком на чипе. Заголовок формы теперь
  **SNI-домены**.

- **Автовыбор после добавления рабочих SNI.** Рабочие SNI-конфигурации теперь
  добавляются как обычные серверы `Kordon <SNI>` (с ` 2`, ` 3`…, если имя
  занято), поэтому они участвуют в автовыборе Направления. У Направления
  включается опция **«Авто»** (если была выключена) и она становится выбранным
  сервером: на главном экране активным показывается **«Авто»**, и приложение
  само выбирает рабочий сервер (urltest). При включённом VPN переключение идёт
  сразу, при выключенном — «Авто» применится при старте туннеля.

## 🎨 Изменено

- **Заголовок формы SNI** теперь **«SNI-домены»** вместо «Русские SNI-домены»:
  список больше не ограничен встроенными доменами.

## 📦 Установка

```bash
adb install -r Kordon-v2.27.2-arm64-v8a.apk
```

Без uninstall! Ставится поверх существующей установки. Настройки и подписки
сохраняются.

</details>

---

Previous release / Предыдущий релиз: [v2.27.1](https://github.com/moseszz007/Kordon/releases/tag/v2.27.1).
