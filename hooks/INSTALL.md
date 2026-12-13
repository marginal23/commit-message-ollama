# Установка хука prepare-commit-msg

Папка `.git/hooks` не переносится при клонировании, поэтому хук хранится здесь, в `hooks/`, и после каждого клонирования его нужно скопировать.

## Что нужно заранее

1. Ollama для Windows: <https://ollama.com/download>.
2. Модель: `ollama pull qwen2.5-coder:1.5b`.
3. Ollama запущена (иконка в трее), API отвечает на `http://localhost:11434`.

## Установка

Вариант 1, скриптом (из корня репозитория):

```powershell
powershell -ExecutionPolicy Bypass -File hooks\install-hook.ps1
```

Вариант 2, вручную: скопировать `hooks/prepare-commit-msg` и `hooks/prepare-commit-msg.ps1` в `.git/hooks/`. У файла `prepare-commit-msg` нет расширения, и концы строк в нём должны быть LF (это задаёт `.gitattributes`).

## Проверка

1. Изменить файл и добавить его в Stage.
2. В Fork в поле сообщения коммита открыть меню и выбрать **Run prepare-commit-msg hook**.
3. В поле появится черновик вида `type(scope): description`. Его можно поправить перед нажатием Commit.

## Настройки (необязательно)

```powershell
git config hooks.ollamaModel qwen2.5-coder:3b
git config hooks.ollamaTimeout 90
git config hooks.ollamaUrl http://localhost:11434/api/generate
```

По умолчанию: модель `qwen2.5-coder:1.5b`, тайм-аут 60 секунд. Первый запрос после запуска Ollama может идти дольше, потому что модель загружается в память.

## Когда хук ничего не пишет

Хук никогда не блокирует коммит. Он молча оставляет поле для ручного ввода и пишет причину в вывод, если:

- сообщение уже введено (или коммит идёт с `-m`, это merge, squash или amend);
- в Stage ничего нет;
- Ollama не запущена или не ответила за 60 секунд;
- ответ модели не похож на `type(scope): description` или длиннее 72 символов;
- модель два раза подряд скопировала строку из диффа вместо описания изменения.

Если изменены только `.md`-файлы, хук сам ставит тип `docs`; только служебные файлы (`.gitignore`, `LICENSE` и т. п.) дают `chore`, только новые файлы дают `feat`. Это нужно потому, что маленькая модель часто ошибается с типом.
