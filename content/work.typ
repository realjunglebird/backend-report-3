#import "../template.typ": *
= Ход работы

Обновим структуру базы данных, добавив в конец скрипта инициализации инструкции, описывающие новые таблицы и настройки (Листинг 1).

#code-block(caption:[init.sql])[```sql
-- Таблица для хранения сессий в БД
CREATE TABLE IF NOT EXISTS sessions (
    id VARCHAR(128) NOT NULL PRIMARY KEY,
    data TEXT NOT NULL,
    last_accessed INT NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Таблица для настроек пользователей (персонализация)
CREATE TABLE IF NOT EXISTS user_preferences (
    user_id INT PRIMARY KEY,
    theme VARCHAR(20) DEFAULT 'light', -- light, dark, colorblind
    language VARCHAR(10) DEFAULT 'ru', -- ru, en
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Добавляем дефолтные настройки для наших тестовых пользователей
INSERT INTO user_preferences (user_id, theme, language) VALUES (1, 'light', 'ru'), (2, 'dark', 'en');

-- Таблица для метаданных загруженных PDF файлов
CREATE TABLE IF NOT EXISTS uploaded_files (
    id INT AUTO_INCREMENT PRIMARY KEY,
    user_id INT NOT NULL,
    original_name VARCHAR(255) NOT NULL,
    stored_name VARCHAR(255) NOT NULL,
    uploaded_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
```]

В корне проекта создадим папку `includes`. В ней создадим класс `DBSessionHandler` (Листинг 2), благодаря которому PHP будет сохранять сессии в БД.

#code-block(caption:[includes/DBSessionHandler.php])[```php
<?php
class DBSessionHandler implements SessionHandlerInterface {
    private $mysqli;

    public function __construct($mysqli) {
        $this->mysqli = $mysqli;
    }

    public function open($path, $name): bool { return true; }
    public function close(): bool { return true; }

    public function read($id): string|false {
        $stmt = $this->mysqli->prepare("SELECT data FROM sessions WHERE id = ?");
        $stmt->bind_param("s", $id);
        $stmt->execute();
        $result = $stmt->get_result();
        if ($row = $result->fetch_assoc()) {
            return $row['data'];
        }
        return "";
    }

    public function write($id, $data): bool {
        $time = time();
        $stmt = $this->mysqli->prepare("REPLACE INTO sessions (id, data, last_accessed) VALUES (?, ?, ?)");
        $stmt->bind_param("ssi", $id, $data, $time);
        return $stmt->execute();
    }

    public function destroy($id): bool {
        $stmt = $this->mysqli->prepare("DELETE FROM sessions WHERE id = ?");
        $stmt->bind_param("s", $id);
        return $stmt->execute();
    }

    public function gc($max_lifetime): int|false {
        $old = time() - $max_lifetime;
        $stmt = $this->mysqli->prepare("DELETE FROM sessions WHERE last_accessed < ?");
        $stmt->bind_param("i", $old);
        $stmt->execute();
        return $stmt->affected_rows;
    }
}
```]

Создадим простой словарь для переключения языков (Листинг 3).

#code-block(caption:[includes/translations.php])[```php
<?php
$translations = [
    'ru' => [
        'welcome' => 'Добро пожаловать',
        'settings' => 'Настройки профиля',
        'theme' => 'Тема оформления',
        'language' => 'Язык',
        'save' => 'Сохранить',
        'upload_pdf' => 'Загрузить PDF документ',
        'my_files' => 'Мои документы',
        'file_name' => 'Имя файла',
        'upload_date' => 'Дата загрузки',
        'download' => 'Скачать',
        'no_files' => 'У вас пока нет загруженных файлов.'
    ],
    'en' => [
        'welcome' => 'Welcome',
        'settings' => 'Profile Settings',
        'theme' => 'Theme',
        'language' => 'Language',
        'save' => 'Save',
        'upload_pdf' => 'Upload PDF Document',
        'my_files' => 'My Documents',
        'file_name' => 'File Name',
        'upload_date' => 'Upload Date',
        'download' => 'Download',
        'no_files' => 'You have no uploaded files yet.'
    ]
];
```]

Обновим главную страницу `index.php`, реализовав персонализацию по трём параметрам: логин, язык и цветовая тема оформления. Также добавим навигацию к новым функциям (Листинг 4). Для простоты будем считать, что «вошёл» пользователь с id = 1 (Иван Иванов).

#code-block(caption:[index.php])[```php
<?php
require_once 'db.php';
require_once 'includes/DBSessionHandler.php';
require_once 'includes/translations.php';

// 1. Подключаем кастомное хранение сессий в БД
$handler = new DBSessionHandler($conn);
session_set_save_handler($handler, true);
session_start();

// Для практики считаем, что авторизован пользователь с ID 1
$current_user_id = 1;
$current_user_name = 'Иван Иванов';

// 2. Загрузка/обновление настроек из БД
if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($_POST['save_settings'])) {
    $new_theme = $_POST['theme'] ?? 'light';
    $new_lang = $_POST['language'] ?? 'ru';

    $stmt = $conn->prepare("INSERT INTO user_preferences (user_id, theme, language) VALUES (?, ?, ?)
                            ON DUPLICATE KEY UPDATE theme = VALUES(theme), language = VALUES(language)");
    $stmt->bind_param("iss", $current_user_id, $new_theme, $new_lang);
    $stmt->execute();
}

// Получаем текущие настройки
$prefs = ['theme' => 'light', 'language' => 'ru'];
$stmt = $conn->prepare("SELECT theme, language FROM user_preferences WHERE user_id = ?");
$stmt->bind_param("i", $current_user_id);
$stmt->execute();
$result = $stmt->get_result();
if ($row = $result->fetch_assoc()) {
    $prefs = $row;
}

// Сохраняем настройки в сессию
$_SESSION['user_theme'] = $prefs['theme'];
$_SESSION['user_lang'] = $prefs['language'];

$lang = $_SESSION['user_lang'];
$t = $translations[$lang] ?? $translations['ru'];
?>
<!DOCTYPE html>
<html lang="<?= $lang ?>">
<head>
    <meta charset="UTF-8">
    <title><?= $t['welcome'] ?> - <?= $current_user_name ?></title>
    <link rel="stylesheet" href="/style.css">
</head>
<body class="theme-<?= $_SESSION['user_theme'] ?>">
    <header>
        <h1><?= $t['welcome'] ?>, <?= htmlspecialchars($current_user_name) ?>!</h1>
        <nav>
            <a href="/"><?= $t['welcome'] ?></a>
            <a href="/upload.php"><?= $t['upload_pdf'] ?></a>
            <a href="/files.php"><?= $t['my_files'] ?></a>
            <a href="/delivery.html">Доставка</a>
            <a href="/contacts.html">Контакты</a>
        </nav>
    </header>

    <main>
        <section class="card">
            <h2><?= $t['settings'] ?></h2>
            <form method="POST" action="">
                <label><?= $t['theme'] ?>:
                    <select name="theme">
                        <option value="light" <?= $prefs['theme']=='light'?'selected':'' ?>>Светлая</option>
                        <option value="dark" <?= $prefs['theme']=='dark'?'selected':'' ?>>Темная</option>
                        <option value="colorblind" <?= $prefs['theme']=='colorblind'?'selected':'' ?>>Для дальтоников</option>
                    </select>
                </label>
                <label><?= $t['language'] ?>:
                    <select name="language">
                        <option value="ru" <?= $prefs['language']=='ru'?'selected':'' ?>>Русский</option>
                        <option value="en" <?= $prefs['language']=='en'?'selected':'' ?>>English</option>
                    </select>
                </label>
                <button type="submit" name="save_settings"><?= $t['save'] ?></button>
            </form>
        </section>

        <p class="info">✅ Сессии хранятся в MySQL. Контент персонализирован (Тема: <?= $_SESSION['user_theme'] ?>, Язык: <?= $_SESSION['user_lang'] ?>)</p>
    </main>
</body>
</html>
```]

В корне проекта создадим папку `uploads`. Создадим скрипт `upload.php`, представляющий форму и обработку загрузки файлов (Листинг 5).

#code-block(caption:[upload.php])[```php
<?php
require_once 'db.php';
require_once 'includes/DBSessionHandler.php';
require_once 'includes/translations.php';

$handler = new DBSessionHandler($conn);
session_set_save_handler($handler, true);
session_start();

$current_user_id = 1;
$lang = $_SESSION['user_lang'] ?? 'ru';
$t = $translations[$lang] ?? $translations['ru'];

$message = '';
if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($_FILES['pdf_file'])) {
    $file = $_FILES['pdf_file'];
    // Проверка: только PDF
    if ($file['type'] === 'application/pdf' && $file['error'] === 0) {
        $original_name = basename($file['name']);
        $stored_name = uniqid('pdf_') . '.pdf';
        $target_path = __DIR__ . '/uploads/' . $stored_name;

        if (move_uploaded_file($file['tmp_name'], $target_path)) {
            $stmt = $conn->prepare("INSERT INTO uploaded_files (user_id, original_name, stored_name) VALUES (?, ?, ?)");
            $stmt->bind_param("iss", $current_user_id, $original_name, $stored_name);
            $stmt->execute();
            $message = "Файл успешно загружен!";
        } else {
            $message = "Ошибка при сохранении файла на сервер.";
        }
    } else {
        $message = "Ошибка: Разрешена загрузка только PDF файлов!";
    }
}
?>
<!DOCTYPE html>
<html lang="<?= $lang ?>">
<head>
    <meta charset="UTF-8">
    <title><?= $t['upload_pdf'] ?></title>
    <link rel="stylesheet" href="/style.css">
</head>
<body class="theme-<?= $_SESSION['user_theme'] ?? 'light' ?>">
    <header>
        <h1><?= $t['upload_pdf'] ?></h1>
        <nav><a href="/"><?= $t['welcome'] ?></a> | <a href="/files.php"><?= $t['my_files'] ?></a></nav>
    </header>
    <main>
        <section class="card">
            <?php if ($message) echo "<p style='color: green; font-weight: bold;'>$message</p>"; ?>
            <form method="POST" enctype="multipart/form-data">
                <input type="file" name="pdf_file" accept="application/pdf" required>
                <button type="submit"><?= $t['upload_pdf'] ?></button>
            </form>
        </section>
    </main>
</body>
</html>
```]

Создадим скрипт `files.php`, представляющий список загруженных на сервер файлов (Листинг 6).

#code-block(caption:[files.php])[```php
<?php
require_once 'db.php';
require_once 'includes/DBSessionHandler.php';
require_once 'includes/translations.php';

$handler = new DBSessionHandler($conn);
session_set_save_handler($handler, true);
session_start();

$current_user_id = 1;
$lang = $_SESSION['user_lang'] ?? 'ru';
$t = $translations[$lang] ?? $translations['ru'];

$files = [];
$stmt = $conn->prepare("SELECT id, original_name, uploaded_at FROM uploaded_files WHERE user_id = ? ORDER BY uploaded_at DESC");
$stmt->bind_param("i", $current_user_id);
$stmt->execute();
$result = $stmt->get_result();
while($row = $result->fetch_assoc()) { $files[] = $row; }
?>
<!DOCTYPE html>
<html lang="<?= $lang ?>">
<head>
    <meta charset="UTF-8">
    <title><?= $t['my_files'] ?></title>
    <link rel="stylesheet" href="/style.css">
</head>
<body class="theme-<?= $_SESSION['user_theme'] ?? 'light' ?>">
    <header>
        <h1><?= $t['my_files'] ?></h1>
        <nav><a href="/"><?= $t['welcome'] ?></a> | <a href="/upload.php"><?= $t['upload_pdf'] ?></a></nav>
    </header>
    <main>
        <section class="card">
            <?php if (empty($files)): ?>
                <p><?= $t['no_files'] ?></p>
            <?php else: ?>
                <table>
                    <thead><tr><th><?= $t['file_name'] ?></th><th><?= $t['upload_date'] ?></th><th></th></tr></thead>
                    <tbody>
                    <?php foreach ($files as $file): ?>
                        <tr>
                            <td><?= htmlspecialchars($file['original_name']) ?></td>
                            <td><?= date('d.m.Y H:i', strtotime($file['uploaded_at'])) ?></td>
                            <td><a href="download.php?id=<?= $file['id'] ?>" class="btn"><?= $t['download'] ?></a></td>
                        </tr>
                    <?php endforeach; ?>
                    </tbody>
                </table>
            <?php endif; ?>
        </section>
    </main>
</body>
</html>
```]

Создадим скрипт `download.php`, представляющий безопасную выдачу файла (Листинг 7).

#code-block(caption:[download.php])[```php
<?php
require_once 'db.php';
require_once 'includes/DBSessionHandler.php';
session_set_save_handler($handler = new DBSessionHandler($conn), true);
session_start();

$current_user_id = 1;

if (isset($_GET['id'])) {
    $file_id = (int)$_GET['id'];
    $stmt = $conn->prepare("SELECT original_name, stored_name FROM uploaded_files WHERE id = ? AND user_id = ?");
    $stmt->bind_param("ii", $file_id, $current_user_id);
    $stmt->execute();
    $result = $stmt->get_result();

    if ($file = $result->fetch_assoc()) {
        $filepath = __DIR__ . '/uploads/' . $file['stored_name'];
        if (file_exists($filepath)) {
            header('Content-Type: application/pdf');
            header('Content-Disposition: attachment; filename="' . $file['original_name'] . '"');
            header('Content-Length: ' . filesize($filepath));
            readfile($filepath);
            exit;
        }
    }
}
die("Файл не найден или доступ запрещен.");
```]

Добавим стили для тем и кнопок в `style.css` (Листинг 8).

#code-block(caption:[style.css])[```css
/* Темы оформления (Персонализация) */
body.theme-light { background-color: #f4f7f6; color: #333; }
body.theme-dark { background-color: #1e1e1e; color: #e0e0e0; }
body.theme-dark header { background: #121212; }
body.theme-dark .card { background: #2c2c2c; color: #e0e0e0; }
body.theme-dark th { background-color: #333; color: #fff; }

body.theme-colorblind { background-color: #fff; color: #000; }
body.theme-colorblind header { background: #005eb8; }
body.theme-colorblind a { color: #0073e6; text-decoration: underline; }

/* Кнопки */
button, .btn {
    background: #3498db; color: white; border: none; padding: 8px 15px;
    border-radius: 4px; cursor: pointer; text-decoration: none; font-size: 0.9em;
}
button:hover, .btn:hover { background: #2980b9; }
form label { margin-right: 15px; font-weight: bold; }
select { padding: 5px; margin-left: 5px; }
```]

Обновим `Dockerfile`, чтобы создать папку для загрузок и дать Apache права на запись в неё:

#code-block(caption:[Dockerfile])[```Dockerfile
FROM php:8.4-apache
RUN docker-php-ext-install mysqli

# Создаем папку для загрузок и даем права веб-серверу
RUN mkdir -p /var/www/html/uploads && chown -R www-data:www-data /var/www/html/uploads

COPY index.php /var/www/html/index.php
COPY style.css /var/www/html/style.css
COPY db.php /var/www/html/db.php
COPY upload.php /var/www/html/upload.php
COPY files.php /var/www/html/files.php
COPY download.php /var/www/html/download.php
COPY includes/ /var/www/html/includes/
```]

Запустим получившееся приложение с помощью команды `docker compose up -d --build`. Откроем главную страницу (Рисунок 1).
#figure(
  image("../assets/ris-1.png"),
  caption: [Главная страница]
)

Применим другие настройки персонализации (Рисунок 2).
#figure(
  image("../assets/ris-2.png"),
  caption: [Главная страница с другими настройками персонализации]
)

Откроем страницу загрузки PDF-документ (Рисунок 3).
#figure(
  image("../assets/ris-3.png"),
  caption: [Страница загрузки PDF-документ]
)

Загрузим PDF-файл (Рисунок 4).
#figure(
  image("../assets/ris-4.png"),
  caption: [Сообщение об успешной загрузке PDF-документ]
)

Перейдём в раздел «Мои файлы». Увидим загруженный только что PDF-документ (Рисунок 5).
#figure(
  image("../assets/ris-5.png"),
  caption: [Загруженный PDF-документ в списке файлов]
)

Совершим скачивание файла. Увидим, что PDF-документ был успешно скачан и открыт (Рисунок 6).
#figure(
  image("../assets/ris-6.png"),
  caption: [Результат скачивания PDF-документа]
)
