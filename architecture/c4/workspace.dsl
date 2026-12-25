workspace "Обработка юридических документов" "Автоматизация работы с юридическими документами из тредов Loop." {
    // Описание и план проверок: ../document-intelligence/ai-quality-controls.md
    // Данные: ../document-intelligence/data-pipeline.md
    // Поиск: ../document-intelligence/rag.md
    // Решение о размещении: ../../docs/adr/0001-llm-hosting.md
    model {
        requester = person "Инициатор" "Передаёт документы и смотрит результат."
        reviewer = person "Согласующий" "Разбирает спорные случаи и принимает решение."

        loop = softwareSystem "Loop" "Интерфейс для загрузки, статусов и согласования в треде." "External"
        bots = softwareSystem "Боты-источники" "Публикуют файлы в тредах. Бот Loop передаёт ИНН со ссылкой на вложение после проверки контрольных цифр без LLM." "External"
        kaiten = softwareSystem "Kaiten" "Справочник контрагентов и их карточки." "External"
        rusprofile = softwareSystem "Rusprofile" "На пилоте сотрудник выгружает отчёт и размещает его на Яндекс Диске." "External"
        reportProvider = softwareSystem "Провайдер отчётов" "Возвращает отчёт по ИНН. В целевой версии заменяет ручную загрузку из Rusprofile." "External"
        disk = softwareSystem "Яндекс Диск" "Оригиналы и готовые файлы в папках по контрагентам." "External"
        mail = softwareSystem "Почтовая система" "Доставляет документы адресатам." "External"
        signing = softwareSystem "Сервис подписания" "Подписывает утверждённую версию файла. Интеграцию нужно согласовать." "External"
        secretManager = softwareSystem "Secret Manager" "Выдаёт сервисным ролям учётные данные. Размещение и продукт уточняются." "External"
        operator = person "Дежурный и владелец AI" "Контролирует SLO, качество и расход инференса."

        automation = softwareSystem "Система обработки юридических документов" "Разбирает документы, оценивает контрагентов и ведёт процесс согласования и отправки." {
            sync = container "Сохранение вложений" "При создании треда с обязательными полями находит или создаёт папку поставщика и сохраняет файлы по типам." "n8n"
            lake = container "Архив версий" "Исходники, JSON и отдельно защищённые отчёты проверок." "Закрытое хранилище S3" "Database"
            backend = container "Backend" "Ведёт заявки, сверяет ИНН, связывает поставщика с карточкой Kaiten. Применяет правила, заполняет формы." "Python (проект)"
            aiService = container "AI Service" "Распознаёт файлы, классифицирует документы, проверяет сроки и признаки подписи, выдаёт оценку риска." "Python (проект)" {
                analysisApi = component "API анализа" "Принимает документы. По accessContextId проверяет заявку, права и версии до поиска." "Python / HTTP API"
                coordinator = component "Координатор анализа" "Координирует разбор файлов и оценку по отчёту. Собирает факты, основания и итог." "Python"
                contentExtraction = component "Извлечение содержимого" "Читает текстовый слой без LLM. Передаёт разрешённые сканы на разбор Qwen3.5. Возвращает качество извлечения или ошибку формата." "Парсеры / Qwen3.5"
                classification = component "Классификация и реквизиты" "Извлекает ИНН из договора и привязывает его к странице. Контрольные цифры проверяет код. Также определяет тип, даты и другие реквизиты." "Python / LLM"
                documentChecks = component "Проверки документа" "Проверяет обязательные поля, срок и признаки подписи и печати. Отмечает непроверяемое." "Python / версионируемые правила"
                counterpartyRisk = component "Оценка контрагента" "Применяет критерии риска к фактам из отчёта. Учитывает свежесть и полноту данных." "Python / версионируемые правила"
                modelClient = component "Клиент модели" "Собирает запрос по версии промпта с разрешённым контекстом и передаёт ответ на проверку." "Внутренний HTTP-клиент"
                indexing = component "Индексация" "Разбивает разрешённую версию на фрагменты. Локально вычисляет эмбеддинги." "Локальная модель"
                inputGuardrails = component "Входные Guardrails" "Проверка инструкций и похожих символов. Spotlighting отделяет документы от команд." "Правила" "Protection"
                retrieval = component "RAG" "Ищет только в выбранных версиях документов заявки. Эмбеддинги и реранкер работают локально." "Гибридный поиск"
                piiSanitizer = component "PII Sanitizer" "Перед генерацией убирает лишние ПДн. Сохраняет нужные реквизиты. Проверяет допуск сканов." "Политика обработки" "Protection"
                outputGuardrails = component "Выходные Guardrails" "Проверяет схему, обязательные поля, допустимые статусы и ссылки. Возвращает безопасный исход при нарушении." "JSON Schema / правила" "Protection"
            }
            inference = container "Сервис инференса" "Закрытый инференс текста и изображений. Нет доступа к внешним системам." "Self-hosted LLM (проект)"
            registry = container "Реестр и задания" "Заявки (requestId), поставщики (counterpartyId), версии документов, права, очередь, векторы и решения." "PostgreSQL + pgvector (проект)" "Database"
            telemetry = container "Сбор телеметрии" "Принимает логи, метрики и трейсы. Оставляет только разрешённые атрибуты." "OpenTelemetry Collector (проект)"
            metrics = container "Prometheus" "Собирает показатели сервиса, GPU и качества." "Prometheus" "Database"
            traces = container "Tempo" "Хранит трейсы обработки заявок." "Grafana Tempo" "Database"
            logs = container "Loki" "Хранит очищенные технические журналы." "Grafana Loki" "Database"
            gpu = container "Метрики GPU" "Загрузка и видеопамять T4." "NVIDIA DCGM Exporter"
            evaluation = container "Проверка качества" "Сравнивает версии на контрольных заявках внутри контура. Судья локальный." "CI / pytest / DeepEval"
            dashboard = container "Дашборд эксплуатации" "Показывает SLO, расходы и качество. Оповещает о нарушениях." "Grafana (проект)"
            aiTelemetry = container "Наблюдаемость AI" "В Production сопоставляет версии, токены, длительность и оценки без содержимого документов." "Self-hosted Langfuse (проект)"
        }

        requester -> rusprofile "Выгружает отчёт поставщика." "Вручную"
        requester -> disk "Добавляет отчёт в папку поставщика." "Вручную"
        requester -> loop "Создаёт заявку. После загрузки отчёта ставит тег." "Интерфейс Loop"
        reviewer -> loop "Согласует в треде." "Интерфейс Loop"
        bots -> loop "Публикуют файлы и передают проверенный ИНН для вложения." "API Loop"
        loop -> backend "Передаёт сообщения, вложения и тег." "События Loop"
        backend -> loop "Читает вложения, публикует результат и запрос согласования." "API Loop"
        backend -> kaiten "Ищет карточку по сверённому ИНН, создаёт при отсутствии, ведёт сведения о контрагентах и сделках." "API Kaiten"
        loop -> sync "Новый тред с обязательными полями." "События Loop"
        sync -> disk "Находит или создаёт папку, сохраняет вложения." "API Яндекс Диска"
        sync -> secretManager "Получает доступ к Диску и Loop." "Сервисная роль"
        backend -> reportProvider "Запрашивает отчёт по ИНН в целевой версии." "API провайдера"
        backend -> lake "Фиксирует оригиналы, читает версии, сохраняет разбор." "S3 API"
        backend -> disk "По тегу читает отчёт. Сохраняет результат." "API Яндекс Диска"
        backend -> mail "Отправляет документы." "Почтовый интерфейс уточняется"
        backend -> signing "Запрашивает подпись." "Интерфейс уточняется"
        backend -> registry "Связывает заявку с поставщиком, хранит версии, задания и векторы. Читает агрегаты." "SQL"
        backend -> secretManager "Получает учётные данные внешних интеграций по своей роли." "Закрытый интерфейс"
        backend -> aiService "Запускает разбор, индексацию и оценку." "HTTPS / внутренний API"
        aiService -> registry "Проверяет права и читает выбранные фрагменты заявки." "SQL"
        aiService -> inference "Передаёт допущенный контекст или скан." "HTTPS / внутренний API"

        backend -> analysisApi "Передаёт задание, для оценки - accessContextId." "HTTPS / внутренний API"
        analysisApi -> registry "Проверяет список версий и права на документы." "SQL"
        analysisApi -> coordinator "Запускает анализ пакета." "Вызов внутри процесса"
        coordinator -> contentExtraction "Извлекает текст и данные о качестве." "Вызов внутри процесса"
        coordinator -> classification "Определяет тип и извлекает реквизиты." "Вызов внутри процесса"
        coordinator -> documentChecks "Проверяет документ по типу и реквизитам." "Вызов внутри процесса"
        coordinator -> counterpartyRisk "Запрашивает оценку по фактам из отчёта." "Вызов внутри процесса"
        coordinator -> indexing "Передаёт допущенную Backend версию для индексации." "Вызов внутри процесса"
        modelClient -> inference "Запрашивает распознавание, разбор или обоснование." "HTTPS / внутренний API"
        contentExtraction -> inputGuardrails "Передаёт страницы сканов для проверки допуска." "Вызов внутри процесса"
        classification -> inputGuardrails "Передаёт минимально необходимый текст." "Вызов внутри процесса"
        coordinator -> retrieval "Запрашивает основания по заявке." "Вызов внутри процесса"
        retrieval -> registry "Читает разрешённые фрагменты." "SQL"
        retrieval -> inputGuardrails "Передаёт отобранный контекст." "Вызов внутри процесса"
        inputGuardrails -> piiSanitizer "Передаёт проверенные данные." "Вызов внутри процесса"
        inputGuardrails -> coordinator "При подозрении возвращает код остановки." "Вызов внутри процесса"
        piiSanitizer -> modelClient "Передаёт допущенный контекст или скан." "Вызов внутри процесса"
        modelClient -> outputGuardrails "Передаёт ответ модели на проверку." "Вызов внутри процесса"
        outputGuardrails -> coordinator "Возвращает проверенный результат или код эскалации." "Вызов внутри процесса"

        evaluation -> lake "Сохраняет закрытые отчёты." "S3 API"
        evaluation -> registry "Записывает только агрегаты и дату прогона." "SQL"
        evaluation -> aiService "Запускает контрольные сценарии в изолированном окружении." "HTTPS"
        evaluation -> inference "Запрашивает оценку локального судьи." "HTTPS"
        backend -> telemetry "Экспортирует SLO, очередь, агрегаты DeepEval и оценки юристов." "OTLP"
        aiService -> telemetry "Передаёт коды, длительности, версии и расход токенов." "OTLP"
        inference -> telemetry "Передаёт длительность вызовов и коды сбоев." "OTLP"
        metrics -> telemetry "Собирает очищенные метрики." "Scrape"
        metrics -> gpu "Собирает показатели T4." "Scrape"
        telemetry -> traces "Экспортирует разрешённые спаны." "OTLP"
        telemetry -> logs "Экспортирует очищенные логи." "OTLP"
        telemetry -> aiTelemetry "В Production передаёт метаданные и оценки." "Закрытый интерфейс"
        dashboard -> metrics "Запрашивает показатели и проверяет условия алертов." "PromQL"
        dashboard -> traces "Запрашивает трейсы." "API"
        dashboard -> logs "Запрашивает журналы." "LogQL"
        operator -> dashboard "Разбирает SLO и эксплуатационные проблемы." "HTTPS"
        operator -> aiTelemetry "Сравнивает качество и расход AI-вызовов по версиям." "HTTPS"
    }

    views {
        systemContext automation "C1" "Пилот с ручной загрузкой отчёта. API другого провайдера, почта и подписание относятся к целевому процессу." {
            include automation requester reviewer operator loop bots kaiten disk rusprofile reportProvider mail signing secretManager
            autoLayout tb 360 170 80
        }

        container automation "C2" "Заявка в Loop и обработка документов. Запрос отчёта по API заменит тег и ручную загрузку в целевой версии." {
            include requester reviewer loop bots kaiten rusprofile reportProvider disk mail signing backend aiService inference registry sync lake secretManager
            autoLayout tb 520 230 120
        }

        component aiService "C3" "Компоненты AI Service от разбора файла до решения по контрагенту." {
            include backend analysisApi coordinator contentExtraction classification documentChecks counterpartyRisk indexing retrieval registry inputGuardrails piiSanitizer modelClient inference outputGuardrails
            autoLayout tb 280 230 80
        }

        component aiService "C3-Security" "Защита пути от входных данных до проверки ответа модели." {
            include backend secretManager analysisApi coordinator contentExtraction classification retrieval registry inputGuardrails piiSanitizer modelClient inference outputGuardrails
            autoLayout lr 360 200 95
        }

        container automation "C2-Observability" "Откуда поступают логи, метрики и трейсы и как дежурный проверяет работу сервиса." {
            include operator backend aiService inference telemetry metrics traces logs gpu dashboard aiTelemetry evaluation lake registry
            exclude "backend -> aiService" "aiService -> inference" "backend -> lake" "aiService -> registry" "evaluation -> aiService" "evaluation -> inference"
            autoLayout lr 370 200 95
        }

        styles {
            element "Element" {
                color #0c2335
            }
            element "Person" {
                shape Person
                background #083f75
                color #ffffff
            }
            element "External" {
                background #8c8496
                color #16131a
            }
            element "Container" {
                background #23a2d9
            }
            element "Database" {
                shape Cylinder
            }
            element "Component" {
                background #63bef2
            }
            element "Protection" {
                background #a9dec9
            }
            relationship "Relationship" {
                color #35465a
                style solid
                routing Curved
                jump true
                width 250
            }

            dark {
                element "Software System" {
                    color #e1e9f2
                }
                element "External" {
                    color #16131a
                }
                relationship "Relationship" {
                    color #c8d6e5
                }
            }
        }
    }

    configuration {
        scope softwaresystem
    }
}
