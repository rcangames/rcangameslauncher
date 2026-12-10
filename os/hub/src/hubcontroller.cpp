#include "hubcontroller.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPointer>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>
#include <QSettings>
#include <QCryptographicHash>

#include <memory>
#include <utility>

namespace {
constexpr const char *kLauncher = "/usr/local/bin/rcan-launch";
constexpr int kMaxRecent = 8;
}

HubController::HubController(QObject *parent)
    : QObject(parent)
{
    m_stores = QVariantList();

    // Defer the first probe so the window is on screen before we spawn
    // `rcan-launch --check` processes.
    QTimer::singleShot(150, this, [this]() {
        checkAvailability();
        loadRecent();
        loadSteamLibrary();
        refreshLocalExeGames();
    });

    // Steam writes appmanifest files while it runs; refresh the library when
    // the Hub regains the screen.
    auto *libraryTimer = new QTimer(this);
    libraryTimer->setInterval(60000);
    connect(libraryTimer, &QTimer::timeout, this, &HubController::loadSteamLibrary);
    libraryTimer->start();
}

HubController::~HubController()
{
    if (m_child) {
        m_child->disconnect(this);
        if (m_child->state() != QProcess::NotRunning) {
            m_child->terminate();
            m_child->waitForFinished(3000);
        }
    }
}

QList<HubController::StoreDescriptor> HubController::descriptors()
{
    // Titles and subtitles are the product surface; ids must exist in
    // /usr/local/share/rcan/allowed-programs.conf or the card is disabled.
    // The order is fixed and is the order of the platform carousel.
    return {
        {QStringLiteral("steam"), QStringLiteral("Steam"),
         QStringLiteral("Linux + Proton kütüphanesi"), QStringLiteral("ST"), QStringLiteral("store"),
         QStringLiteral("#66c0f4"), QStringLiteral("steam.svg")},
        {QStringLiteral("heroic"), QStringLiteral("Epic Games"),
         QStringLiteral("Heroic ve Wine ile"), QStringLiteral("EP"), QStringLiteral("store"),
         QStringLiteral("#e9e9e9"), QStringLiteral("epic.svg")},
        {QStringLiteral("heroic"), QStringLiteral("GOG"),
         QStringLiteral("Heroic üzerinden GOG"), QStringLiteral("GO"), QStringLiteral("store"),
         QStringLiteral("#b060d8"), QStringLiteral("gog.svg")},
        {QStringLiteral("chromium-xcloud"), QStringLiteral("Xbox Cloud"),
         QStringLiteral("Tarayıcıda xCloud"), QStringLiteral("XB"), QStringLiteral("cloud"),
         QStringLiteral("#56b947"), QStringLiteral("xbox.svg")},
    };
}

void HubController::refresh()
{
    checkAvailability();
    loadRecent();
    loadSteamLibrary();
}

void HubController::setBusy(bool busy)
{
    if (m_busy == busy)
        return;
    m_busy = busy;
    emit busyChanged();
}

void HubController::setStatus(const QString &line)
{
    if (m_statusLine == line)
        return;
    m_statusLine = line;
    emit statusLineChanged();
}

void HubController::setError(const QString &error)
{
    m_lastError = error;
    emit lastErrorChanged();
}

void HubController::checkAvailability()
{
    // One synchronous-free pass: each store is probed with a short-lived
    // process, chained so that at most one `rcan-launch --check` runs at a time.
    const auto list = descriptors();
    m_stores.clear();
    for (const auto &store : list) {
        QVariantMap entry;
        entry.insert(QStringLiteral("id"), store.id);
        entry.insert(QStringLiteral("title"), store.title);
        entry.insert(QStringLiteral("subtitle"), store.subtitle);
        entry.insert(QStringLiteral("glyph"), store.glyph);
        entry.insert(QStringLiteral("kind"), store.kind);
        entry.insert(QStringLiteral("brandColor"), store.brandColor);
        // The logo is optional: without the file the monogram is shown, and no
        // broken image request is made to a path that does not exist.
        const QString logoPath = QStringLiteral("/usr/local/share/rcan/logos/") + store.logoFile;
        entry.insert(QStringLiteral("logoFile"),
                     QFileInfo(logoPath).isFile() ? store.logoFile : QString());
        entry.insert(QStringLiteral("available"), false);
        entry.insert(QStringLiteral("checked"), false);
        m_stores.append(entry);
    }
    emit storesChanged();

    if (!QFile::exists(QLatin1String(kLauncher))) {
        setError(QStringLiteral("rcan-launch bulunamadı; oturum doğru "
                                "kurulmamış"));
        return;
    }

    // Probe asynchronously, one store at a time. A synchronous wait here would
    // freeze the first frame for up to four seconds per store.
    m_checkIndex = 0;
    runNextCheck();
}

void HubController::runNextCheck()
{
    if (m_checkIndex >= m_stores.size())
        return;

    const QVariantMap entry = m_stores.at(m_checkIndex).toMap();
    const QString id = entry.value(QStringLiteral("id")).toString();
    const int index = m_checkIndex;

    if (m_checkProcess) {
        m_checkProcess->deleteLater();
        m_checkProcess = nullptr;
    }

    auto *process = new QProcess(this);
    m_checkProcess = process;
    auto advanced = std::make_shared<bool>(false);

    auto advance = [this, index, id, advanced](bool available) {
        if (*advanced)
            return;
        *advanced = true;

        if (index < m_stores.size()) {
            QVariantMap updated = m_stores.at(index).toMap();
            if (updated.value(QStringLiteral("id")).toString() == id) {
                updated.insert(QStringLiteral("available"), available);
                updated.insert(QStringLiteral("checked"), true);
                m_stores[index] = updated;
                emit storesChanged();
            }
        }
        ++m_checkIndex;
        QTimer::singleShot(0, this, &HubController::runNextCheck);
    };

    connect(process, &QProcess::errorOccurred, this,
            [advance](QProcess::ProcessError error) {
                if (error == QProcess::FailedToStart)
                    advance(false);
            });
    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [advance](int exitCode, QProcess::ExitStatus status) {
                advance(status == QProcess::NormalExit && exitCode == 0);
            });

    // A hung probe must not stall the chain forever.
    auto *watchdog = new QTimer(process);
    watchdog->setSingleShot(true);
    connect(watchdog, &QTimer::timeout, process, [process]() {
        if (process->state() != QProcess::NotRunning)
            process->kill();
    });
    watchdog->start(3000);

    process->start(QLatin1String(kLauncher), {QStringLiteral("--check"), id});
}

QString HubController::recentFilePath() const
{
    // Same resolution the shell tools use ($XDG_STATE_HOME/rcan), so the Hub
    // and rcan-launch always agree on where the recent list lives.
    QString base = qEnvironmentVariable("XDG_STATE_HOME");
    if (base.isEmpty())
        base = QDir::homePath() + QStringLiteral("/.local/state");
    QDir dir(base + QStringLiteral("/rcan"));
    if (!dir.exists())
        dir.mkpath(QStringLiteral("."));
    return dir.filePath(QStringLiteral("recent.json"));
}

void HubController::loadRecent()
{
    m_recent.clear();

    QFile file(recentFilePath());
    if (!file.open(QIODevice::ReadOnly)) {
        emit recentChanged();
        return;
    }

    const auto document = QJsonDocument::fromJson(file.readAll());
    for (const auto &value : document.array()) {
        const QJsonObject object = value.toObject();
        QVariantMap entry;
        entry.insert(QStringLiteral("id"), object.value(QStringLiteral("id")).toString());
        entry.insert(QStringLiteral("title"), object.value(QStringLiteral("title")).toString());
        entry.insert(QStringLiteral("appId"), object.value(QStringLiteral("appId")).toString());
        entry.insert(QStringLiteral("when"), object.value(QStringLiteral("when")).toString());
        m_recent.append(entry);
    }
    emit recentChanged();
}

void HubController::saveRecent()
{
    QJsonArray array;
    for (const auto &value : std::as_const(m_recent)) {
        const QVariantMap entry = value.toMap();
        QJsonObject object;
        object.insert(QStringLiteral("id"), entry.value(QStringLiteral("id")).toString());
        object.insert(QStringLiteral("title"), entry.value(QStringLiteral("title")).toString());
        object.insert(QStringLiteral("appId"), entry.value(QStringLiteral("appId")).toString());
        object.insert(QStringLiteral("when"), entry.value(QStringLiteral("when")).toString());
        array.append(object);
    }

    QFile file(recentFilePath());
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        qWarning("rcan-hub: cannot write %s", qPrintable(file.fileName()));
        return;
    }
    file.write(QJsonDocument(array).toJson(QJsonDocument::Compact));
}

void HubController::recordRecent(const QString &storeId, const QString &title,
                                 const QString &appId)
{
    QVariantMap entry;
    entry.insert(QStringLiteral("id"), storeId);
    entry.insert(QStringLiteral("title"), title);
    entry.insert(QStringLiteral("appId"), appId);
    entry.insert(QStringLiteral("when"),
                 QDateTime::currentDateTime().toString(Qt::ISODate));

    // Deduplicate on (id, appId) so "Continue" is the last thing actually played.
    QVariantList updated;
    updated.append(entry);
    for (const auto &value : std::as_const(m_recent)) {
        const QVariantMap existing = value.toMap();
        if (existing.value(QStringLiteral("id")).toString() == storeId
            && existing.value(QStringLiteral("appId")).toString() == appId) {
            continue;
        }
        if (updated.size() >= kMaxRecent)
            break;
        updated.append(existing);
    }

    m_recent = updated;
    saveRecent();
    emit recentChanged();
}

void HubController::loadSteamLibrary()
{
    // Steam keeps one appmanifest_<appid>.acf per installed app. Parsing it is
    // the only dependency-free way to list the library without Steam's API.
    QVariantList games;
    const QStringList roots = {
        QDir::homePath() + QStringLiteral("/.steam/steam/steamapps"),
        QDir::homePath() + QStringLiteral("/.local/share/Steam/steamapps"),
        QDir::homePath() + QStringLiteral("/.steam/root/steamapps"),
    };

    static const QRegularExpression keyValue(
        QStringLiteral(R"re("([A-Za-z_]+)"\s+"([^"]*)")re"));

    QStringList seen;
    for (const QString &root : roots) {
        QDir dir(root);
        if (!dir.exists())
            continue;

        const auto manifests = dir.entryInfoList({QStringLiteral("appmanifest_*.acf")},
                                                 QDir::Files, QDir::Name);
        for (const auto &info : manifests) {
            QFile file(info.absoluteFilePath());
            if (!file.open(QIODevice::ReadOnly))
                continue;
            const QString content = QString::fromUtf8(file.readAll());

            QString appId;
            QString name;
            auto it = keyValue.globalMatch(content);
            while (it.hasNext()) {
                const auto match = it.next();
                const QString key = match.captured(1);
                if (key == QLatin1String("appid"))
                    appId = match.captured(2);
                else if (key == QLatin1String("name"))
                    name = match.captured(2);
            }

            if (appId.isEmpty() || name.isEmpty())
                continue;
            if (name.contains(QStringLiteral("Steam Linux Runtime"), Qt::CaseInsensitive)
                || name.contains(QStringLiteral("Proton"), Qt::CaseInsensitive)) {
                continue;
            }
            if (seen.contains(appId))
                continue;
            seen.append(appId);

            QVariantMap game;
            game.insert(QStringLiteral("appId"), appId);
            game.insert(QStringLiteral("title"), name);
            games.append(game);
        }
    }

    m_steamGames = games;
    emit steamGamesChanged();
}

void HubController::launchStore(const QString &storeId)
{
    if (m_child)
        return;

    QString title = storeId;
    for (const auto &value : std::as_const(m_stores)) {
        const QVariantMap entry = value.toMap();
        if (entry.value(QStringLiteral("id")).toString() == storeId) {
            if (!entry.value(QStringLiteral("available")).toBool()) {
                setError(QStringLiteral("%1 bu yapıda kurulu değil")
                             .arg(entry.value(QStringLiteral("title")).toString()));
                return;
            }
            title = entry.value(QStringLiteral("title")).toString();
            break;
        }
    }

    recordRecent(storeId, title);
    startChild({storeId}, title);
}

void HubController::launchSteamApp(const QString &appId)
{
    if (m_child)
        return;
    if (appId.isEmpty() || !appId.toLongLong()) {
        setError(QStringLiteral("Geçersiz Steam uygulama kimliği"));
        return;
    }

    QString title = QStringLiteral("Steam uygulaması %1").arg(appId);
    for (const auto &value : std::as_const(m_steamGames)) {
        const QVariantMap game = value.toMap();
        if (game.value(QStringLiteral("appId")).toString() == appId)
            title = game.value(QStringLiteral("title")).toString();
    }

    recordRecent(QStringLiteral("steam"), title, appId);
    startChild({QStringLiteral("steam"), QStringLiteral("-applaunch"), appId}, title);
}

void HubController::refreshLocalExeGames()
{
    QSettings settings(QStringLiteral("RCAN Games"), QStringLiteral("Local EXE Games"));
    const QVariantList saved = settings.value(QStringLiteral("games")).toList();
    QVariantList valid;
    for (const QVariant &value : saved) {
        const QVariantMap entry = value.toMap();
        const QString path = entry.value(QStringLiteral("path")).toString();
        const QFileInfo info(path);
        if (info.isFile() && info.suffix().compare(QStringLiteral("exe"), Qt::CaseInsensitive) == 0)
            valid.append(entry);
    }
    m_localExeGames = valid;
    emit localExeGamesChanged();
}

void HubController::addLocalExeGame(const QString &nameInput, const QString &pathInput, const QString &prefixInput)
{
    const QString name = nameInput.trimmed();
    const QString allowedRootPath = QDir::homePath() + QStringLiteral("/Games/RCAN");
    if (!QDir().mkpath(allowedRootPath)) {
        setError(QStringLiteral("Oyun klasörü oluşturulamadı: %1").arg(allowedRootPath));
        return;
    }
    QString requestedPath = pathInput.trimmed();
    if (requestedPath == QStringLiteral("~"))
        requestedPath = QDir::homePath();
    else if (requestedPath.startsWith(QStringLiteral("~/")))
        requestedPath = QDir::homePath() + requestedPath.mid(1);
    const QFileInfo info(requestedPath);
    const QString canonical = info.canonicalFilePath();
    const QString allowedRoot = QFileInfo(allowedRootPath).canonicalFilePath();
    const QString prefixName = prefixInput.trimmed().isEmpty()
        ? QStringLiteral("system") : prefixInput.trimmed();
    static const QRegularExpression validPrefix(QStringLiteral("^[a-z0-9_-]{1,32}$"));
    if (name.isEmpty() || name.size() > 48 || canonical.isEmpty()
        || !info.isFile() || info.suffix().compare(QStringLiteral("exe"), Qt::CaseInsensitive) != 0
        || allowedRoot.isEmpty()
        || !(canonical == allowedRoot || canonical.startsWith(allowedRoot + QLatin1Char('/')))
        || (prefixName != QStringLiteral("system") && !validPrefix.match(prefixName).hasMatch())) {
        setError(QStringLiteral("Yalnızca ~/Games/RCAN içindeki mevcut .exe dosyaları eklenebilir"));
        return;
    }

    const QString id = QString::fromLatin1(QCryptographicHash::hash(
        canonical.toUtf8(), QCryptographicHash::Sha256).toHex().left(16));
    for (const QVariant &value : std::as_const(m_localExeGames)) {
        if (value.toMap().value(QStringLiteral("id")).toString() == id) {
            setError(QStringLiteral("Bu EXE zaten oyun listesinde"));
            return;
        }
    }

    QVariantMap entry;
    entry.insert(QStringLiteral("id"), id);
    entry.insert(QStringLiteral("name"), name);
    entry.insert(QStringLiteral("path"), canonical);
    entry.insert(QStringLiteral("prefix"), prefixName);
    m_localExeGames.append(entry);
    QSettings settings(QStringLiteral("RCAN Games"), QStringLiteral("Local EXE Games"));
    settings.setValue(QStringLiteral("games"), m_localExeGames);
    settings.sync();
    emit localExeGamesChanged();
    setError(QString());
    setStatus(QStringLiteral("%1 oyun listesine eklendi").arg(name));
}

void HubController::removeLocalExeGame(const QString &id)
{
    QVariantList kept;
    for (const QVariant &value : std::as_const(m_localExeGames)) {
        if (value.toMap().value(QStringLiteral("id")).toString() != id)
            kept.append(value);
    }
    m_localExeGames = kept;
    QSettings settings(QStringLiteral("RCAN Games"), QStringLiteral("Local EXE Games"));
    settings.setValue(QStringLiteral("games"), m_localExeGames);
    settings.sync();
    emit localExeGamesChanged();
}

void HubController::launchLocalExeGame(const QString &id)
{
    for (const QVariant &value : std::as_const(m_localExeGames)) {
        const QVariantMap entry = value.toMap();
        if (entry.value(QStringLiteral("id")).toString() != id)
            continue;
        const QString path = QFileInfo(entry.value(QStringLiteral("path")).toString()).canonicalFilePath();
        const QString root = QFileInfo(QDir::homePath() + QStringLiteral("/Games/RCAN")).canonicalFilePath();
        if (path.isEmpty() || root.isEmpty() || !path.startsWith(root + QLatin1Char('/'))) {
            setError(QStringLiteral("EXE yolu artık güvenli oyun klasörünün içinde değil"));
            return;
        }
        const QString prefix = entry.value(QStringLiteral("prefix"), QStringLiteral("system")).toString();
        QStringList command;
        if (prefix == QStringLiteral("system")) {
            // Keep each manually-added Windows game in its own persistent
            // Wine prefix under XDG_DATA_HOME (that directory is exposed by
            // the game sandbox). This avoids an ephemeral ~/.wine in bwrap.
            const QString dataHome = qEnvironmentVariable(
                "XDG_DATA_HOME", QDir::homePath() + QStringLiteral("/.local/share"));
            const QString winePrefix = dataHome + QStringLiteral("/rcan/exe-prefixes/") + id;
            if (!QDir().mkpath(winePrefix)) {
                setError(QStringLiteral("Wine prefix klasörü oluşturulamadı"));
                return;
            }
            command = {QStringLiteral("/usr/bin/env"),
                       QStringLiteral("WINEPREFIX=") + winePrefix,
                       QStringLiteral("/usr/bin/wine"), path};
        } else {
            command = {QStringLiteral("/usr/local/bin/rcan-compat"),
                       QStringLiteral("run"), prefix, path};
        }
        QStringList args = {QStringLiteral("--profile"), QStringLiteral("game"), QStringLiteral("--")};
        args += command;
        const bool started = QProcess::startDetached(QStringLiteral("/usr/local/bin/rcan-sandbox"), args);
        if (!started)
            setError(QStringLiteral("Oyun Wine sandbox içinde başlatılamadı"));
        else
            setStatus(QStringLiteral("%1 başlatıldı").arg(entry.value(QStringLiteral("name")).toString()));
        return;
    }
    setError(QStringLiteral("Oyun kaydı bulunamadı"));
}

void HubController::launchBrowser(const QString &input)
{
    if (m_child)
        return;

    QUrl url(input.trimmed());
    if (url.scheme().isEmpty())
        url = QUrl(QStringLiteral("https://") + input.trimmed());
    if ((url.scheme() != QLatin1String("https") && url.scheme() != QLatin1String("http"))
        || url.host().isEmpty()) {
        setError(QStringLiteral("Geçerli bir http/https adresi girin"));
        return;
    }

    const QString normalized = url.toString(QUrl::FullyEncoded);
    recordRecent(QStringLiteral("chromium-browser"), QStringLiteral("RCAN Browser"), normalized);
    startChild({QStringLiteral("chromium-browser"), normalized}, QStringLiteral("RCAN Browser"));
}

void HubController::launchRecent(int index)
{
    if (index < 0 || index >= m_recent.size())
        return;

    const QVariantMap entry = m_recent.at(index).toMap();
    const QString id = entry.value(QStringLiteral("id")).toString();
    const QString appId = entry.value(QStringLiteral("appId")).toString();

    // appId is provider-specific: a Steam numeric ID, but a normalized URL
    // for browser history. Route by the recorded launcher ID before reading it.
    if (id == QStringLiteral("steam")) {
        launchSteamApp(appId);
    } else if (id == QStringLiteral("chromium-browser")) {
        launchBrowser(appId);
    } else {
        launchStore(id);
    }
}

void HubController::startChild(const QStringList &arguments, const QString &label)
{
    setError(QString());
    setBusy(true);
    setStatus(QStringLiteral("%1 başlatılıyor…").arg(label));
    m_activeStore = label;
    emit activeStoreChanged();

    m_child = new QProcess(this);
    m_child->setProcessChannelMode(QProcess::MergedChannels);
    m_child->setProgram(QLatin1String(kLauncher));
    m_child->setArguments(arguments);

    connect(m_child, &QProcess::errorOccurred, this, [this, label](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            setError(QStringLiteral("%1 başlatılamadı (başlatıcı eksik olabilir)").arg(label));
        }
    });

    connect(m_child, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, label](int exitCode, QProcess::ExitStatus status) {
                const QString output = QString::fromUtf8(m_child->readAll()).trimmed();
                m_child->deleteLater();
                m_child = nullptr;

                setBusy(false);
                m_activeStore.clear();
                emit activeStoreChanged();
                emit childRunningChanged();

                if (status == QProcess::CrashExit) {
                    setError(QStringLiteral("%1 çöktü").arg(label));
                } else if (exitCode != 0) {
                    setError(output.isEmpty()
                                 ? QStringLiteral("%1, %2 koduyla kapandı").arg(label).arg(exitCode)
                                 : QStringLiteral("%1, %2 koduyla kapandı: %3")
                                       .arg(label)
                                       .arg(exitCode)
                                       .arg(output.left(400)));
                } else {
                    setStatus(QStringLiteral("%1 kapandı").arg(label));
                }
            });

    connect(m_child, &QProcess::started, this, [this]() {
        setBusy(false);
        setStatus(QStringLiteral("%1 çalışıyor").arg(m_activeStore));
        emit childRunningChanged();
    });

    m_child->start();
    emit childRunningChanged();
}

void HubController::stopChild()
{
    if (!m_child)
        return;
    m_child->terminate();
    if (!m_child->waitForFinished(4000)) {
        m_child->kill();
        m_child->waitForFinished(2000);
    }
}
