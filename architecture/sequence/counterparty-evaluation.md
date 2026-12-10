# Оценка решения по контрагенту в треде Loop

```mermaid
sequenceDiagram
    actor Requester as Сотрудник (инициатор)
    participant Bot as Бот Loop
    participant Chat as Loop
    participant Backend
    participant Kaiten
    participant Rusprofile
    box transparent AI Service
        participant API as API анализа
        participant Coordinator as Координатор анализа
        participant Extraction as Извлечение содержимого
        participant Classification as Классификация и реквизиты
        participant ModelClient as Клиент модели
        participant Checks as Проверки документа
        participant Risk as Оценка контрагента
    end
    participant Inference as Сервис инференса

    Requester->>Chat: Загружает договор в тред
    Bot->>Bot: Проверяет формат и контрольные цифры введённого ИНН без LLM
    Bot->>Chat: Публикует проверенный ИНН и идентификатор вложения
    Chat-)Backend: Событие о вложении
    Chat-)Backend: Событие с ИНН от бота
    Note over Chat,Backend: Backend сопоставляет события по треду и вложению. Порядок их доставки может различаться.
    Backend->>Chat: Скачивает договор
    Chat-->>Backend: Файл договора
    Backend->>API: POST /parse_contract (файл договора)
    API->>Coordinator: Запускает разбор
    Coordinator->>Extraction: Извлекает текст, для скана использует OCR
    Extraction-->>Coordinator: Текст и качество
    Coordinator->>Classification: Определяет тип, извлекает ИНН и реквизиты
    Classification->>ModelClient: Запрашивает разбор текста
    ModelClient->>Inference: Запрашивает извлечение полей
    Inference-->>ModelClient: Результат модели
    ModelClient-->>Classification: Поля после проверки структуры
    Classification-->>Coordinator: Тип, ИНН, реквизиты и источники
    Coordinator-->>API: Результат разбора
    API-->>Backend: Реквизиты и ссылки на страницы или причина неполного разбора

    Backend->>Backend: Сверяет ИНН от бота с ИНН, независимо извлечённым из договора
    opt ИНН из договора однозначен и совпадает с ИНН от бота
        Backend->>Kaiten: Ищет карточку по ИНН
        Kaiten-->>Backend: Результат поиска
        opt Поиск успешно завершился и карточка отсутствует
            Backend->>Kaiten: Создаёт карточку со сверённым ИНН
            Kaiten-->>Backend: Созданная карточка или ошибка
            Note over Backend,Kaiten: Backend сериализует поиск и создание по ИНН. После тайм-аута сверяет результат поиском перед новой попыткой создания.
        end
        opt Есть одна карточка, найденная или созданная
            Backend->>Rusprofile: Получает отчёт по сверённому ИНН через API
            Rusprofile-->>Backend: Отчёт и дата или ошибка получения
        end
    end

    alt ИНН совпали, карточка найдена или создана и отчёт актуален
        Backend->>API: POST /get_recommendation (ИНН от бота, разбор, карточка и отчёт)
        API->>Coordinator: Запускает оценку
        opt Отчёт получен в виде файла
            Coordinator->>Extraction: Извлекает содержимое отчёта
            Extraction-->>Coordinator: Текст и качество
        end
        Coordinator->>Classification: Извлекает факты из отчёта и ссылки на источники
        Classification-->>Coordinator: Факты и источники
        Coordinator->>Checks: Проверяет обязательные поля, срок и признаки подписи
        Checks-->>Coordinator: Результаты проверок и ограничения
        Coordinator->>Risk: Применяет критерии риска к фактам
        Risk-->>Coordinator: Оценка и основания
        Coordinator-->>API: Решение и основания
        API-->>Backend: Решение, основания и источники
    else ИНН не удалось сверить, карточка недоступна или нет актуального отчёта
        Note right of Backend: Формирует итог «недостаточно данных» и указывает причину
    end

    Backend->>Chat: Публикует решение и основания в исходном треде
    Chat-)Requester: Показывает итог и источники
    Requester->>Chat: Оценивает решение
    Note over Requester,Backend: Решение публикуется для оценки человеком. Из записей в Kaiten допускается только создание отсутствующей карточки. Подписание, почта и выгрузка на Яндекс Диск отключены.
```
