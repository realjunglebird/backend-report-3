#import "../template.typ": *
= Ход работы

Добавим статические страницы. Для этого создадим в корне проекта каталог `nginx/html`. Создадим в нём два файла: `delivery.html` (Листинг 1) и `contacts.html` (Листинг 2).

#code-block(caption:[nginx/html/delivery.html])[```html
<!DOCTYPE html>
<html lang="ru">
<head>
    <meta charset="UTF-8">
    <title>Доставка - Маркетплейс</title>
</head>
<body>
    <h1>Информация по доставке</h1>
    <p>Мы осуществляем доставку по всей России курьерскими службами СДЭК и Почтой России.</p>
    <p>Срок доставки: от 2 до 7 дней.</p>
    <a href="index.php">Вернуться на главную</a>
</body>
</html>
```]

#code-block(caption:[nginx/html/contacts.html])[```html
<!DOCTYPE html>
<html lang="ru">
<head>
    <meta charset="UTF-8">
    <title>Контакты - Маркетплейс</title>
</head>
<body>
    <h1>Контакты и реквизиты</h1>
    <p><strong>ООО "Маркетплейс"</strong></p>
    <p>ИНН: 1234567890 | КПП: 123456789</p>
    <p>Телефон: +7 (999) 123-45-67</p>
    <p>Email: support@marketplace.local</p>
    <a href="index.php">Вернуться на главную</a>
</body>
</html>
```]

Настроим конфигурацию nginx. Укажем, какие пути отдавать статически, а какие отправлять на Apache. Для этого создадим в каталоге `nginx` файл `nginx.conf` (Листинг 3).

#code-block(caption:[nginx/nginx.conf])[```conf
server {
    listen 80;
    server_name localhost;

    # 1. Обработка статических страниц (хранятся внутри контейнера Nginx)
    location = /delivery.html {
        root /usr/share/nginx/html;
        try_files $uri $uri/ =404;
    }

    location = /contacts.html {
        root /usr/share/nginx/html;
        try_files $uri $uri/ =404;
    }

    # 2. Обработка динамических страниц (проксирование на Apache)
    location / {
        proxy_pass http://web:80;
        proxy_redirect off;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```]
Обернём каталог `nignx` в отдельный контейнер. Для этого создадим в нём файл `Dockerfile` (Листинг 4).
#code-block(caption:[nginx/Dockerfile])[```Dockerfile
FROM nginx:latest
# Копируем конфиг
COPY nginx.conf /etc/nginx/conf.d/default.conf
# Копируем статические страницы внутрь контейнера
COPY html/ /usr/share/nginx/html/
```]

Обновим файл `docker-compose.yml` (Листинг 5), связав все три контейнера.

#code-block(caption:[docker-compose.yml])[```yaml
services:
  # Контейнер обратного прокси (NGINX)
  nginx:
    build: ./nginx
    ports:
      - "8080:80" # Внешний порт 8080 маппим на внутренний 80 Nginx
    depends_on:
      - web
    networks:
      - app-network

  # Контейнер веб-сервера (Apache + PHP)
  web:
    build: .
    # Убираем проброс портов наружу, так как заходим через Nginx
    expose:
      - "80"
    volumes:
      # Монтируем текущую папку для динамических PHP файлов
      - ./:/var/www/html
    depends_on:
      db:
        condition: service_healthy
    networks:
      - app-network

  # Контейнер базы данных (MySQL)
  db:
    image: mysql:8.4
    environment:
      MYSQL_ROOT_PASSWORD: rootpassword
      MYSQL_DATABASE: appDB
      MYSQL_USER: user
      MYSQL_PASSWORD: password
    volumes:
      - db_data:/var/lib/mysql
      - ./init.sql:/docker-entrypoint-initdb.d/init.sql:ro
    healthcheck:
      test: ["CMD", "mysqladmin", "ping", "-h", "localhost", "-uroot", "-prootpassword"]
      interval: 5s
      timeout: 5s
      retries: 10
    networks:
      - app-network

volumes:
  db_data:

networks:
  app-network:
    driver: bridge
```]

Обновим динамическую страницу `index.php` (Листинг 6).

#code-block(caption:[index.php])[```php
<?php
// Подключаем скрипт с настройками БД
require_once 'db.php';

// Получаем список пользователей
$users = [];
$result_users = $conn->query("SELECT id, name, email FROM users");
if ($result_users && $result_users->num_rows > 0) {
    while($row = $result_users->fetch_assoc()) {
        $users[] = $row;
    }
}

// Получаем список заказов с именами пользователей (JOIN)
$orders = [];
$sql_orders = "SELECT o.id, u.name as user_name, o.product_name, o.amount, o.created_at
               FROM orders o
               JOIN users u ON o.user_id = u.id
               ORDER BY o.created_at DESC";
$result_orders = $conn->query($sql_orders);
if ($result_orders && $result_orders->num_rows > 0) {
    while($row = $result_orders->fetch_assoc()) {
        $orders[] = $row;
    }
}
?>
<!DOCTYPE html>
<html lang="ru">
<head>
    <meta charset="UTF-8">
    <title>Маркетплейс - Главная</title>
    <!-- Подключаем наш CSS -->
    <link rel="stylesheet" href="/style.css">
</head>
<body>
    <header>
        <h1>Добро пожаловать в Маркетплейс!</h1>
        <nav>
            <a href="/">Главная</a>
            <a href="/delivery.html">Доставка</a>
            <a href="/contacts.html">Контакты</a>
        </nav>
    </header>

    <main>
        <section class="card">
            <h2>Наши покупатели</h2>
            <table>
                <thead>
                    <tr><th>ID</th><th>Имя</th><th>Email</th></tr>
                </thead>
                <tbody>
                    <?php foreach ($users as $user): ?>
                        <tr>
                            <td><?= $user['id'] ?></td>
                            <td><?= htmlspecialchars($user['name']) ?></td>
                            <td><?= htmlspecialchars($user['email']) ?></td>
                        </tr>
                    <?php endforeach; ?>
                </tbody>
            </table>
        </section>

        <section class="card">
            <h2>Последние заказы</h2>
            <table>
                <thead>
                    <tr><th>№ Заказа</th><th>Покупатель</th><th>Товар</th><th>Сумма</th><th>Дата</th></tr>
                </thead>
                <tbody>
                    <?php foreach ($orders as $order): ?>
                        <tr>
                            <td>#<?= $order['id'] ?></td>
                            <td><?= htmlspecialchars($order['user_name']) ?></td>
                            <td><?= htmlspecialchars($order['product_name']) ?></td>
                            <td><?= number_format($order['amount'], 2, ',', ' ') ?> ₽</td>
                            <td><?= date('d.m.Y H:i', strtotime($order['created_at'])) ?></td>
                        </tr>
                    <?php endforeach; ?>
                </tbody>
            </table>
        </section>
    </main>
</body>
</html>
```]

Запустим получившееся приложение с помощью команды `docker compose up -d --build`. Затем протестируем получившийся API при помощи инструмента Curl (Рисунок 1).

#figure(
  image("../assets/ris-1.png"),
  caption: [Получить список всех пользователей (GET)]
)

#figure(
  image("../assets/ris-2.png"),
  caption: [Получить одного пользователя по ID (GET)]
)

#figure(
  image("../assets/ris-3.png"),
  caption: [Создать нового пользователя (POST)]
)

#figure(
  image("../assets/ris-4.png"),
  caption: [Обновить данные пользователя (PUT)]
)

#figure(
  image("../assets/ris-5.png"),
  caption: [Получить список всех заказов (GET)]
)

#figure(
  image("../assets/ris-6.png"),
  caption: [Создать новый заказ для существующего пользователя (POST)]
)

#figure(
  image("../assets/ris-7.png"),
  caption: [Обновить сумму и название заказа (PUT)]
)

#figure(
  image("../assets/ris-8.png"),
  caption: [Удалить заказ (DELETE)]
)

#figure(
  image("../assets/ris-9.png"),
  caption: [Удалить пользователя и проверка каскадного удаления (DELETE)]
)
