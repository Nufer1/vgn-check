// F12 на https://hub.vgnlab.com с согласия владельца. Только чтение.
(() => {
  "use strict";
  if (location.origin !== "https://hub.vgnlab.com" || window !== window.top) {
    console.warn("Откройте главную вкладку https://hub.vgnlab.com/");
    return;
  }
  const rows = [];
  const num = v => /^\d{1,15}$/.test(String(v)) ? Number(v) : "—";
  for (const area of ["localStorage", "sessionStorage"]) {
    try {
      const store = window[area];
      for (let i = 0; i < store.length; i++) {
        const key = store.key(i);
        if (!key) continue;
        const index = /macroIndex(\d+)$/i.exec(key);
        if (!index && !/^macro-/i.test(key)) continue;
        const raw = store.getItem(key);
        if (raw === null) continue;
        const row = {Хранилище: area, Ключ: key};
        if (index) {
          rows.push({...row, Тип: "Индекс привязки", Кнопка: num(index[1]), Индекс: num(raw)});
          continue;
        }
        let config;
        try { config = JSON.parse(raw); }
        catch { rows.push({...row, Тип: "Ошибка JSON"}); continue; }
        const list = Array.isArray(config) ? config : config?.list;
        row.nextMacroId = num(config?.nextMacroId);
        if (!Array.isArray(list)) {
          rows.push({...row, Тип: "Неизвестный формат списка"});
          continue;
        }
        const active = list.filter(entry =>
          ["actions", "contexts", "macrolist", "Events", "content"].some(field =>
            Array.isArray(entry?.[field]) && entry[field].length > 0));
        rows.push({...row, Тип: list.length ? "Список" : "Пустой список",
          Слотов: list.length, "С действиями": active.length});
      }
    } catch { console.warn("Не удалось полностью проверить " + area); }
  }
  if (rows.length) console.table(rows);
  else console.log("В доступных данных известных ключей VGN не найдено.");
  console.log("Кнопка — внутренний номер. С действиями — число записей с распознанными непустыми массивами.");
  console.log("Индексы, счётчики и пустые списки не подтверждают удаление или использование макроса. История изменений недоступна.");
})();
