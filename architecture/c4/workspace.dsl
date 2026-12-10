workspace "Обработка юридических документов" "Автоматизация работы с юридическими документами из тредов Loop." {
    model {
        requester = person "Инициатор" "Передаёт документы и смотрит результат."
        reviewer = person "Согласующий" "Разбирает спорные случаи и принимает решение."

        loop = softwareSystem "Loop" "Интерфейс для загрузки, статусов и согласования в треде." "External"
        bots = softwareSystem "Боты-источники" "Публикуют файлы в тредах. Бот Loop передаёт ИНН со ссылкой на вложение после проверки контрольных цифр без LLM." "External"
        kaiten = softwareSystem "Kaiten" "Справочник контрагентов и их карточки." "External"
        rusprofile = softwareSystem "Rusprofile" "Возвращает отчёты о контрагентах по запросу." "External"
        disk = softwareSystem "Яндекс Диск" "Оригиналы и готовые файлы в папках по контрагентам." "External"
        mail = softwareSystem "Почтовая система" "Доставляет документы адресатам." "External"
        signing = softwareSystem "Сервис подписания" "Подписывает утверждённую версию файла. Интеграцию нужно согласовать." "External"

        automation = softwareSystem "Система обработки юридических документов" "Разбирает документы, оценивает контрагентов и ведёт процесс согласования и отправки." {
            backend = container "Backend" "Ведёт дело, сверяет ИНН от бота с ИНН из договора, находит или создаёт карточку в Kaiten, применяет правила и заполняет формы." "Python (проект)"
            aiService = container "AI Service" "Распознаёт файлы, классифицирует документы, проверяет сроки и признаки подписи, выдаёт оценку риска." "Python (проект)" {
                analysisApi = component "API анализа" "Принимает файлы для разбора или материалы для оценки. Проверяет вход и возвращает структурированный результат." "Python / HTTP API"
                coordinator = component "Координатор анализа" "Координирует разбор файлов и оценку по отчёту. Собирает факты, основания и итог." "Python"
                contentExtraction = component "Извлечение содержимого" "Читает текстовый слой и распознаёт сканы. Возвращает качество извлечения или ошибку формата." "Парсеры / OCR"
                classification = component "Классификация и реквизиты" "Извлекает ИНН из договора и привязывает его к странице. Контрольные цифры проверяет код. Также определяет тип, даты и другие реквизиты." "Python / LLM"
                documentChecks = component "Проверки документа" "Проверяет обязательные поля, срок и признаки подписи и печати. Отмечает непроверяемое." "Python / версионируемые правила"
                counterpartyRisk = component "Оценка контрагента" "Применяет критерии риска к фактам из отчёта. Учитывает свежесть и полноту данных." "Python / версионируемые правила"
                modelClient = component "Клиент модели" "Подставляет шаблон запроса и проверяет структуру ответа модели." "Внутренний HTTP-клиент"
            }
            inference = container "Сервис инференса" "Обслуживает модель для извлечения сведений из документов." "Self-hosted LLM (проект)"
            registry = container "Реестр и задания" "Распарсенные документы, задания, ссылки, решения и аудит." "PostgreSQL + pgvector (проект)" "Database"
        }

        requester -> loop "Загружает документы и смотрит статус." "Интерфейс Loop"
        reviewer -> loop "Согласует в треде." "Интерфейс Loop"
        bots -> loop "Публикуют файлы и передают проверенный ИНН для вложения." "API Loop"
        loop -> backend "Доставляет события треда." "События Loop"
        backend -> loop "Читает вложения, публикует результат и запрос согласования." "API Loop"
        backend -> kaiten "Ищет карточку по сверённому ИНН, создаёт при отсутствии, ведёт сведения о контрагентах и сделках." "API Kaiten"
        backend -> rusprofile "Запрашивает отчёт по ИНН." "API Rusprofile"
        backend -> disk "Читает и сохраняет файлы." "API Яндекс Диска"
        backend -> mail "Отправляет документы." "Почтовый интерфейс уточняется"
        backend -> signing "Запрашивает подпись." "Интерфейс уточняется"
        backend -> registry "Хранит документы, векторы, задания и аудит." "SQL"
        backend -> aiService "Запрашивает разбор или оценку." "HTTPS / внутренний API"
        aiService -> inference "Запрашивает извлечение и классификацию." "HTTPS / внутренний API"

        backend -> analysisApi "Запрашивает разбор или оценку." "HTTPS / внутренний API"
        analysisApi -> coordinator "Запускает анализ пакета." "Вызов внутри процесса"
        coordinator -> contentExtraction "Извлекает текст и данные о качестве." "Вызов внутри процесса"
        coordinator -> classification "Определяет тип и извлекает реквизиты." "Вызов внутри процесса"
        coordinator -> documentChecks "Проверяет документ по типу и реквизитам." "Вызов внутри процесса"
        coordinator -> counterpartyRisk "Запрашивает оценку по фактам из отчёта." "Вызов внутри процесса"
        classification -> modelClient "Запрашивает разбор текста." "Вызов внутри процесса"
        modelClient -> inference "Запрашивает извлечение и классификацию." "HTTPS / внутренний API"
    }

    views {
        container automation "C2" "Контейнеры целевой системы и её внешние интеграции." {
            include requester reviewer loop bots kaiten rusprofile disk mail signing backend aiService inference registry
            autoLayout tb 520 230 120
        }

        component aiService "C3" "Компоненты AI Service от разбора файла до решения по контрагенту." {
            include backend analysisApi coordinator contentExtraction classification documentChecks counterpartyRisk modelClient inference
            autoLayout tb 280 230 80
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
