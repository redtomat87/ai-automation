# Оценка решения по контрагенту в треде Loop

```mermaid
sequenceDiagram
    actor Requester as Сотрудник (инициатор)
    actor Reviewer as Согласующий
    participant Bot as Бот Loop
    participant Chat as Loop
    participant Backend
    participant Kaiten
    participant Sync as n8n
    participant Disk as Яндекс Диск
    participant DB as PostgreSQL + pgvector
    box transparent AI Service
        participant API as API анализа
        participant Coordinator as Координатор анализа
        participant Extraction as Извлечение содержимого
        participant Classification as Классификация и реквизиты
        participant Indexing as Индексация
        participant RAG as Поиск по заявке
        participant Guard as Входные Guardrails и PII Sanitizer
        participant ModelClient as Клиент модели
        participant Out as Выходные Guardrails
        participant Checks as Проверки документа
        participant Risk as Оценка контрагента
    end
    participant Inference as Сервис инференса

    Requester->>Chat: Создаёт тред с обязательными полями и договором
    Chat-)Sync: Новый тред с заполненными полями
    Sync->>Disk: Находит папку поставщика или создаёт её
    Sync->>Disk: Сохраняет вложения по типам документов
    Bot->>Bot: Проверяет формат и контрольные цифры введённого ИНН без LLM
    Bot->>Chat: Публикует проверенный ИНН и идентификатор вложения
    Chat-)Backend: Сообщение с вложением (id, channel_id, root_id, file_ids)
    Chat-)Backend: Сообщение с ИНН и ссылкой на вложение
    Note over Chat,Backend: Проверяем канал и user_id бота. Для треда берёт root_id или id первого сообщения.
    Note over Backend,DB: Связывает сообщения по треду и файлу независимо от порядка получения
    Backend->>DB: Сохраняет событие и задание одной транзакцией с проверкой idempotency_key
    Note over Backend,DB: Одна заявка - один requestId. Повтор не создаёт второе задание.
    Backend->>Chat: Скачивает договор
    Chat-->>Backend: Файл договора
    Note over Backend: Проверяет тип и размер, фиксирует версию в S3
    Backend->>API: POST /parse_contract (без ИНН от бота)
    API->>Coordinator: Запускает разбор
    Coordinator->>Extraction: Читает текстовый слой
    opt Скан или изображение
        Extraction->>Guard: Проверяет, можно ли обработать страницу или область
        break Страница запрещена или есть признаки инъекции
            Guard-->>Coordinator: Код остановки для Backend и ручного разбора
        end
        Guard->>ModelClient: Разрешённое изображение
        ModelClient->>Inference: Распознавание Qwen3.5
        Inference-->>ModelClient: Блоки и таблицы
        ModelClient->>Out: Проверка ответа
        Out-->>Coordinator: Проверенный разбор
    end
    Extraction-->>Coordinator: Текстовый слой и качество
    Coordinator->>Classification: Определяет тип, извлекает ИНН и реквизиты
    Classification->>Guard: Проверка текста, похожих символов и границ данных (Spotlighting)
    break Подозрительное содержимое документа
        Guard-->>Coordinator: Остановка и передача человеку через Backend
    end
    Guard->>ModelClient: Допущенные поля
    ModelClient->>Inference: Запрашивает извлечение полей
    Inference-->>ModelClient: Результат модели
    ModelClient->>Out: Проверка структуры и источников
    Out-->>Coordinator: Тип, ИНН, реквизиты и источники
    Coordinator-->>API: Результат разбора
    API-->>Backend: Реквизиты и ссылки на страницы или причина неполного разбора

    Backend->>Backend: Сравнивает ИНН из заявки с ИНН поставщика из договора
    opt Поставщик определён однозначно и ИНН совпали
        Backend->>DB: Находит или создаёт поставщика по ИНН и связывает counterpartyId с requestId
        Backend->>Kaiten: Ищет карточку по ИНН
        Kaiten-->>Backend: Результат поиска
        opt Поиск успешно завершился и карточка отсутствует
            Backend->>Kaiten: Создаёт карточку со сверённым ИНН
            Kaiten-->>Backend: Созданная карточка или ошибка
            Note over Backend,Kaiten: При потере ответа Backend сначала ищет карточку по ИНН. При неясном результате вызывает человека.
        end
        opt Есть одна карточка, найденная или созданная
            Backend->>DB: Сохраняет внешний kaitenCardId отдельно от counterpartyId
            Note over Backend,Disk: На пилоте отчёт загружает сотрудник. В целевой версии Backend запросит его по API другого провайдера.
            loop До получения актуального отчёта
                Backend->>DB: Сохраняет ожидание и освобождает воркер
                Requester->>Disk: Загружает отчёт Rusprofile в папку поставщика
                Requester->>Chat: Ставит тег в исходном треде
                Chat-)Backend: Тег о загрузке отчёта
                Backend->>Disk: Запрашивает отчёт из папки поставщика
                Disk-->>Backend: Файл и метаданные или файл отсутствует
                opt Файл получен
                    Backend->>Backend: Фиксирует версию в S3, сверяет дату и ИНН
                    break ИНН в отчёте не совпал с ИНН заявки
                        Backend->>DB: Передаёт заявку человеку без автоматической оценки
                    end
                end
                opt Файл отсутствует или устарел
                    Backend->>Chat: Просит загрузить актуальный отчёт и повторить тег
                end
            end
            Backend->>API: Передаёт проверенные пункты договора и таблицы отчёта для индексации
            API->>Coordinator: Запускает индексацию
            Coordinator->>Indexing: Разбивает текст на фрагменты и локально вычисляет эмбеддинги
            Indexing-->>Coordinator: Фрагменты и векторы
            Coordinator-->>API: Результат индексации
            API-->>Backend: Фрагменты и векторы
            Backend->>DB: Сохраняет индекс с правами и версиями
        end
    end

    alt ИНН совпали, карточка найдена или создана и отчёт актуален
        Backend->>DB: Сохраняет для requestId список версий договора, карточки, отчёта и правил
        DB-->>Backend: Ссылка на список версий (accessContextId)
        Backend->>API: POST /get_recommendation (accessContextId, ИНН, разбор, карточка, отчёт)
        break Отсутствует accessContextId
            API-->>Backend: 422 без поиска и вызова модели
        end
        API->>DB: Сверяет операцию, заявку, версии и права инициатора на документы
        break Список недействителен или относится к другой проверке
            API-->>Backend: 403 без поиска и вызова модели
        end
        break Проверка прав недоступна
            API-->>Backend: 503 без поиска и вызова модели
        end
        API->>Coordinator: Запускает оценку
        opt Отчёт получен в виде файла
            Coordinator->>Extraction: Извлекает содержимое отчёта
            Extraction-->>Coordinator: Текст и качество
        end
        Coordinator->>Classification: Извлекает факты из отчёта и ссылки на источники
        Classification-->>Coordinator: Факты и источники
        Coordinator->>Checks: Проверяет обязательные поля, срок и признаки подписи
        Checks-->>Coordinator: Результаты проверок и ограничения
        loop Для каждого обязательного критерия
            Coordinator->>RAG: Запрашивает основания по заявке
            RAG->>DB: Точный и смысловой поиск с ограничением прав и версий
            DB-->>RAG: Разрешённые кандидаты
            RAG->>Guard: Фрагменты после локального ранжирования
            break Подозрительная инструкция в источнике
                Guard-->>Coordinator: Остановка и передача человеку через Backend
            end
            Guard->>ModelClient: Только разрешённый контекст
            ModelClient->>Inference: Запрашивает обоснование
            Inference-->>ModelClient: Вывод и ссылки
            ModelClient->>Out: Проверка формата и оснований
            Out-->>Coordinator: Результат или причина передачи человеку
        end
        Coordinator->>Risk: Применяет критерии риска к фактам
        Risk-->>Coordinator: Оценка и основания
        Coordinator-->>API: Решение и основания
        API-->>Backend: Решение, основания и источники
    else Расхождение ИНН или неоднозначная карточка
        Note right of Backend: Формирует итог «недостаточно данных» и указывает причину
    end

    Backend->>DB: Повторно проверяет доступ к документам и версии
    Note over Backend: Выбирает сведения, которые можно показать всем участникам приватного канала
    break Доступ отозван или публикация запрещена
        Backend->>DB: Запрещает публикацию и фиксирует причину
    end
    Backend->>Chat: Публикует проверенный итог или безопасный статус по шаблону
    Chat-)Requester: Показывает разрешённый итог или статус
    Chat-)Reviewer: Показывает те же сведения, что и остальным участникам канала
    Reviewer->>Chat: Подтверждает или исправляет решение
    Chat-)Backend: Решение человека по конкретной версии оценки
    Backend->>DB: Сохраняет отдельно от решения модели
    Note over Requester,Backend: Подписание и отправка поставщику отключены.
```
