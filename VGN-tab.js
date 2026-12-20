// Запуск в F12 на уже открытой странице без перезагрузки.
(() => {
  if (location.origin !== "https://hub.vgnlab.com" || window !== window.top) {
    console.warn("Нужна уже открытая вкладка https://hub.vgnlab.com/");
    return;
  }
  const time = ms => new Date(ms).toLocaleString("ru-RU", {timeZoneName:"short"});
  console.log("Начало загрузки текущего документа:", time(performance.timeOrigin));
  const groups = new Map();
  for (const entry of performance.getEntriesByType("resource")) {
    if (new URL(entry.name, location.href).origin !== location.origin) continue;
    const when = time(performance.timeOrigin + entry.startTime);
    groups.set(when, (groups.get(when) || 0) + 1);
  }
  if (groups.size) console.table(Array.from(groups, ([Время, Ресурсов]) => ({Время, Ресурсов})));
  console.log("Только текущий документ. Загрузка ресурсов может быть фоновой или из кэша.");
})();
