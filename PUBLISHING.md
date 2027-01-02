# Выпуск Ai ReaStems на GitHub

- Репозиторий проекта — `Aiwist/ai-reastems`.
- Короткое описание — «Локальное разделение аудио на стемы в REAPER на базе audio.cpp и stems.cpp».
- Ветка репозитория по умолчанию — `main`. В ней находятся README и два скриншота в `Media/screenshots/`.
- Тег GitHub Release — `v0.10.0`. Заголовок — **Ai ReaStems 0.10.0**. Текст — из
  [RELEASE_NOTES.md](RELEASE_NOTES.md).
- В **Release assets** приложите `Ai_ReaStems_Setup_0.10.0_Windows.zip`
  и `Ai_ReaStems_Setup_0.10.0_Windows.zip.sha256` из `D:\!Release`.

После публикации тега, ZIP и контрольной суммы проверьте доступность файлов
по ссылкам из `index.xml`. Затем опубликуйте подготовленный коммит общего
индекса `Aiwist/ai-scripts` с добавленной версией 0.10.0. Предыдущий выпуск
доступен в общем индексе.

Содержимое репозитория включает исходники и зависимые файлы для сборки
установщика. Для пользователей укажите установочный ZIP из **Release
assets**. Модели, отчёты и рабочий кэш хранятся локально у пользователей.

Сформировать манифест и новый архив для будущей версии можно так.

```powershell
python tools/prepare_payload.py
python tools/make_index.py
python tools/package_release.py --output-dir 'D:\!Release'
```

Сборщик проверяет состав и SHA‑256 файлов. Файлы с именем уже готового
выпуска сохраняются в первоначальном виде.
