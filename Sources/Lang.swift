import Foundation

/// Язык интерфейса. По умолчанию — английский; русский включается в Настройках.
/// Язык читается один раз при запуске, после смены приложение перезапускается.
enum Lang: String, CaseIterable {
    case en, ru

    static let current: Lang = Lang(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .en

    var title: String { self == .en ? "English" : "Русский" }

    static func set(_ l: Lang) { UserDefaults.standard.set(l.rawValue, forKey: "language") }
}

/// Строка интерфейса. В коде пишется по-русски, для английского берётся перевод из словаря.
func L(_ ru: String) -> String {
    guard Lang.current == .en else { return ru }
    return english[ru] ?? ru
}

private let english: [String: String] = [
    // Снимки и история
    "Скриншот": "Screenshot",
    "yyyy-MM-dd 'в' HH.mm.ss": "yyyy-MM-dd 'at' HH.mm.ss",
    "Скопировано в буфер": "Copied to clipboard",
    "Нужно разрешение «Запись экрана»": "Screen Recording permission needed",
    "Системные настройки → Конфиденциальность и безопасность → Запись экрана → включи Shotty ":
        "System Settings → Privacy & Security → Screen & System Audio Recording → turn on Shotty ",
    "(если он там уже есть — удали кнопкой «−» и добавь заново). Потом перезапусти Shotty.":
        "(if it's already listed, remove it with “−” and add it again). Then relaunch Shotty.",
    "Открыть настройки": "Open Settings",
    "Перезапустить Shotty": "Relaunch Shotty",
    "Отмена": "Cancel",
    "Не удалось снять — проверь разрешение «Запись экрана»": "Couldn't capture — check the Screen Recording permission",
    "История": "History",
    "Скрыть": "Hide",
    "Открыть папку истории": "Open History Folder",
    "Очистить историю": "Clear History",
    "Очистить историю скриншотов?": "Clear screenshot history?",
    "Файлы из истории будут удалены. Копии в твоей папке сохранения не трогаются.":
        "Files in the history will be deleted. Copies in your save folder are not affected.",
    "Очистить": "Clear",
    "Пусто": "Empty",
    "Наведи, чтобы увидеть всю историю": "Hover to see the whole history",
    "Клик — открыть · Тащи — перенести файл": "Click to open · Drag to move the file",
    "Показать в Finder": "Show in Finder",
    "Закрепить поверх окон": "Pin Above All Windows",
    "Удалить": "Delete",
    "Редактировать (стрелки, размытие…)": "Edit (arrows, blur…)",
    "Открыть в QuickTime": "Open in QuickTime",
    "Открыть в Просмотре": "Open in Preview",
    "Распознать текст": "Recognize Text",
    "Сохранить как…": "Save As…",
    "Удалить из истории": "Delete from History",
    "История пуста": "History is empty",

    // Редактор
    "Стрелка (A)": "Arrow (A)",
    "Рамка (R)": "Rectangle (R)",
    "Маркер (H)": "Highlighter (H)",
    "Размытие (B)": "Blur (B)",
    "Карандаш (P)": "Pen (P)",
    "Текст (T)": "Text (T)",
    "Номер шага (N)": "Step Number (N)",
    "Текст…": "Text…",
    "Не удалось открыть картинку": "Couldn't open the image",
    "Редактор — ": "Editor — ",
    "Толщина линий и размер текста": "Line width and text size",
    "Отменить (⌘Z)": "Undo (⌘Z)",
    "Повторить (⇧⌘Z)": "Redo (⇧⌘Z)",
    "Копировать": "Copy",
    "Скопировать результат (⌘C)": "Copy the result (⌘C)",
    "Готово": "Done",
    "Сохранить в историю и скопировать (Enter)": "Save to history and copy (Return)",
    "Скопировано": "Copied",
    "Не удалось сохранить": "Couldn't save",
    "Сохранено и скопировано": "Saved and copied",
    "Сохранено": "Saved",
    "Сохранить изменения?": "Save changes?",
    "Пометки будут наложены на скриншот в истории.": "Annotations will be applied to the screenshot in the history.",
    "Сохранить": "Save",
    "Не сохранять": "Don't Save",

    // Закреплённое окно, просмотр, OCR
    "Копировать (⌘C)": "Copy (⌘C)",
    "Редактировать": "Edit",
    "Открыть": "Open",
    "Закрыть (Esc)": "Close (Esc)",
    "Тащи — двигать · Колёсико — размер · ⌥+колёсико — прозрачность · Двойной клик / Esc — закрыть":
        "Drag to move · Scroll to resize · ⌥ + scroll for opacity · Double-click or Esc to close",
    "Закрыть": "Close",
    "✓ Скопировано": "✓ Copied",
    "Текст не найден": "No text found",
    "Текст скопирован: ": "Text copied: ",
    "Копировать текст": "Copy Text",
    "Закрепить": "Pin",
    "Ищу текст…": "Finding text…",
    "Текст недоступен": "Text unavailable",
    "Текста нет": "No text",
    "✓ Текст скопирован": "✓ Text copied",
    "✓ Снимок скопирован": "✓ Screenshot copied",
    "✓ Весь текст скопирован": "✓ All text copied",

    // Запись
    "видео": "video",
    "Видео": "Video",
    "Экран не найден": "Screen not found",
    "Делаю GIF…": "Making GIF…",
    "Видео не записалось": "The video wasn't recorded",
    "Видео сохранено": "Video saved",
    "Запись": "Recording",
    "GIF готов и скопирован": "GIF ready and copied",
    "GIF готов": "GIF ready",
    "Пустая запись": "Empty recording",
    "Не удалось создать GIF": "Couldn't create the GIF",
    "Нет кадров": "No frames",
    "Не удалось сохранить GIF": "Couldn't save the GIF",
    "Звук: настраивается в Настройках": "Sound: set it up in Settings",
    "Отменить запись": "Cancel recording",
    "Остановить и сохранить": "Stop and save",
    "Выдели область для записи %@": "Select an area to record %@",
    "Не удалось записать: %@": "Couldn't record: %@",

    // Длинный скриншот
    "отмена": "cancel",
    "Выдели область, которую будешь прокручивать": "Select the area you're going to scroll",
    "Крути вниз колёсиком (не спеша)  ·  ": "Scroll down slowly  ·  ",
    "⚠️ Слишком быстро — прокрути чуть назад  ·  ": "⚠️ Too fast — scroll back a little  ·  ",
    "Достигнут максимум высоты — жми «Готово»": "Maximum height reached — press “Done”",
    "Склеено кадров: %@  ·  ": "Frames stitched: %@  ·  ",
    "высота %@ pt": "height %@ pt",
    "Начинаю…": "Starting…",
    "Склеиваю…": "Stitching…",
    "Длинный скриншот": "Scrolling Screenshot",
    "Длинный скриншот скопирован": "Scrolling screenshot copied",
    "Длинный скриншот сохранён": "Scrolling screenshot saved",

    // Действия
    "Скриншот области": "Capture Area",
    "Скриншот окна": "Capture Window",
    "Весь экран": "Full Screen",
    "Длинный скриншот (со скроллом)": "Scrolling Screenshot",
    "Запись экрана в GIF": "Record Screen to GIF",
    "Запись экрана в видео (MP4)": "Record Screen to Video (MP4)",
    "Распознать текст с экрана": "Recognize Text on Screen",
    "Редактировать последний": "Edit Last Screenshot",
    "Закрепить последний поверх окон": "Pin Last Screenshot",
    "Показать / скрыть историю": "Show / Hide History",

    // Панель в строке меню
    "Выйти из Shotty": "Quit Shotty",
    "Настройки": "Settings",
    "Настройки…": "Settings…",
    "Область": "Area",
    "Окно": "Window",
    "Длинный": "Scrolling",
    "Стоп": "Stop",
    "Закрепить последний": "Pin Last Screenshot",
    "Последние": "Recent",
    "Сразу копировать в буфер": "Copy to clipboard",
    "Показывать историю после снимка": "Show history after capture",
    "Открывать редактор после снимка": "Open editor after capture",
    "Сохранять копию в папку": "Save a copy to folder",
    "Закончить длинный скриншот": "Finish Scrolling Screenshot",
    "Остановить запись": "Stop Recording",

    // Настройки
    "Нажми сочетание…": "Press shortcut…",
    "— нет —": "— none —",
    "macOS не пропускает сочетания только с ⌥ — добавь ⌘ или ⌃": "macOS blocks shortcuts with only ⌥ — add ⌘ or ⌃",
    "Настройки Shotty": "Shotty Settings",
    "Живёт в строке меню · скриншоты, GIF и видео": "Lives in the menu bar · screenshots, GIF and video",
    "Основное": "General",
    "Горячие клавиши": "Shortcuts",
    "Выбрать…": "Choose…",
    "После снимка": "After Capture",
    "Копировать в буфер обмена": "Copy to clipboard",
    "Показывать историю в углу": "Show history in the corner",
    "Карточка справа внизу, раскрывается при наведении": "A card in the bottom-right corner that expands on hover",
    "Сразу открывать редактор": "Open the editor right away",
    "Вместо карточки истории": "Instead of the history card",
    "Звук затвора": "Shutter sound",
    "Тень у скриншота окна": "Window screenshot shadow",
    "Сохранение": "Saving",
    "Папка": "Folder",
    "Хранить в истории": "Keep in history",
    "Прятать карточку через": "Hide the card after",
    "Значок в строке меню": "Menu bar icon",
    "Запускать при входе в систему": "Launch at login",
    "Без значка Shotty работает по горячим клавишам. Чтобы открыть настройки, запусти Shotty ещё раз из «Программ» или Spotlight.":
        "Without the icon Shotty works through shortcuts. To open Settings, launch Shotty again from Applications or Spotlight.",
    "Язык": "Language",
    "Shotty перезапустится": "Shotty will relaunch",
    "Кадров в секунду": "Frames per second",
    "Больше — плавнее, но тяжелее файл": "More is smoother but makes a bigger file",
    "Ширина": "Width",
    "исходная": "original",
    "%@ к/с": "%@ fps",
    "%@ сек": "%@ sec",
    "%@ шт.": "%@ shots",
    "GIF до 2 минут. В буфер кладётся файлом — в Telegram и Slack вставляется с анимацией.":
        "GIFs up to 2 minutes. Copied as a file, so it pastes animated into Telegram and Slack.",
    "Видео MP4": "MP4 Video",
    "Звук системы": "System audio",
    "То, что играет на Mac": "Whatever is playing on your Mac",
    "Микрофон": "Microphone",
    "macOS спросит разрешение при первом включении": "macOS asks for permission the first time",
    "60 кадров/с в разрешении Retina, H.264. Остановка — кнопкой «Стоп» или тем же сочетанием клавиш.":
        "60 fps at Retina resolution, H.264. Stop with the Stop button or the same shortcut.",
    "Сбросить": "Reset",
    "Вернуть по умолчанию (%@)": "Reset to default (%@)",
    "Использовать ⌘⇧3 / ⌘⇧4 / ⌘⇧5": "Use ⌘⇧3 / ⌘⇧4 / ⌘⇧5",
    "Вместо системных снимков экрана (они выключатся)": "Instead of the system screenshot shortcuts (they will be turned off)",
    "Кликни по сочетанию и нажми новое. ⌫ — отключить, Esc — отмена. ":
        "Click a shortcut and press a new one. ⌫ disables it, Esc cancels. ",
    "Чтобы занять ⌘⇧3/4/5, сначала выключи их в Системных настройках → Клавиатура → Сочетания клавиш → Снимки экрана. ":
        "To use ⌘⇧3/4/5, first turn them off in System Settings → Keyboard → Keyboard Shortcuts → Screenshots. ",
    "Сочетания только с ⌥ macOS не пропускает.": "macOS doesn't allow shortcuts with only ⌥.",
    "Разрешить": "Allow",
    "Перезапустить": "Relaunch",
    "Нет доступа к записи экрана": "No screen recording access",
    "Включи Shotty в разделе «Запись экрана» и перезапусти": "Turn on Shotty in Screen & System Audio Recording and relaunch",
    "Доступ есть": "Access granted",
    "Нет доступа": "No access",
    "Разрешение «Запись экрана» выдано": "Screen Recording permission granted",
    "⌘⇧3 / 4 / 5 теперь у Shotty": "⌘⇧3 / 4 / 5 now belong to Shotty",
    "Системные снимки экрана возвращены": "System screenshot shortcuts restored",
    "Не получилось изменить автозапуск": "Couldn't change launch at login",
    "Сочетание занято другой программой: %@": "Shortcut is taken by another app: %@",

    // Первый запуск
    "Shotty запущен · %@ — скриншот области": "Shotty is running · %@ to capture an area",
    "Сделать Shotty главным для скриншотов?": "Make Shotty your screenshot tool?",
    "⌘⇧3 — весь экран, ⌘⇧4 — область, ⌘⇧5 — длинный скриншот.\n\n":
        "⌘⇧3 — full screen, ⌘⇧4 — area, ⌘⇧5 — scrolling screenshot.\n\n",
    "Системные сочетания снимков экрана будут выключены. Вернуть их можно в любой момент: Настройки Shotty → Горячие клавиши.":
        "The system screenshot shortcuts will be turned off. You can bring them back at any time in Shotty Settings → Shortcuts.",
    "Да, ⌘⇧3 / 4 / 5": "Yes, use ⌘⇧3 / 4 / 5",
    "Нет, оставить ⌃⇧": "No, keep ⌃⇧",
]
