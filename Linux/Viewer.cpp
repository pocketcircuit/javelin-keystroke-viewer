#include <QActionGroup>
#include <QApplication>
#include <QCloseEvent>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLabel>
#include <QMainWindow>
#include <QMenuBar>
#include <QPainter>
#include <QSettings>
#include <QStyle>
#include <QSvgRenderer>
#include <QSystemTrayIcon>
#include <QTimer>
#include <QVBoxLayout>
#include <QXmlStreamReader>
#include <algorithm>
#include <cstdlib>

extern "C" {
void *viewer_open();
char *viewer_poll(void *);
void viewer_layout(void *, const char *);
void viewer_close(void *);
}

class Board : public QWidget {
    QString resource;
    QSvgRenderer artwork;
    QList<QRectF> keys;
    QJsonArray pressed;

public:
    void display(const QJsonObject &state) {
        const QString next = state["layout"].toString();
        if (next != resource) {
            resource = next;
            QFile file(":/" + next + ".svg");
            if (!file.open(QIODevice::ReadOnly)) qFatal("Missing keyboard artwork");
            const auto svg = file.readAll();
            artwork.load(svg);
            keys.clear();
            QXmlStreamReader xml(svg);
            while (!xml.atEnd()) {
                xml.readNext();
                if (!xml.isStartElement() || xml.name() != QStringLiteral("rect")) continue;
                const auto a = xml.attributes();
                keys.append(QRectF(a.value("x").toDouble(), a.value("y").toDouble(),
                                   a.value("width").toDouble(), a.value("height").toDouble()));
            }
            std::sort(keys.begin(), keys.end(), [](QRectF a, QRectF b) {
                return a.y() == b.y() ? a.x() < b.x() : a.y() < b.y();
            });
        }
        pressed = state["pressed"].toArray();
        update();
    }

protected:
    void paintEvent(QPaintEvent *) override {
        if (!artwork.isValid()) return;
        const QRectF bounds = artwork.viewBoxF();
        const qreal scale = std::min(width() / bounds.width(), height() / bounds.height());
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing);
        p.translate((width() - bounds.width() * scale) / 2, (height() - bounds.height() * scale) / 2);
        p.scale(scale, scale);
        p.setPen(Qt::NoPen);
        for (int i = 0; i < keys.size(); ++i) {
            p.setBrush(pressed.at(i).toBool() ? QColor("#57a6ff") : QColor("#fafafa"));
            p.drawRoundedRect(keys[i], 27, 27);
        }
        artwork.render(&p, bounds);
    }
};

class Window : public QMainWindow {
protected:
    void closeEvent(QCloseEvent *event) override {
        if (QSystemTrayIcon::isSystemTrayAvailable()) {
            hide();
            event->ignore();
        } else {
            QMainWindow::closeEvent(event);
            QApplication::quit();
        }
    }
};

int main(int argc, char **argv) {
    QApplication app(argc, argv);
    app.setApplicationName("Javelin Keystroke Viewer");
    app.setOrganizationName("Javelin");
    void *driver = viewer_open();
    Window window;
    window.setWindowTitle(app.applicationName());
    auto *central = new QWidget;
    window.setCentralWidget(central);
    auto *stack = new QVBoxLayout(central);
    auto *status = new QLabel;
    auto *row = new QHBoxLayout;
    QList<QLabel *> tape;
    for (int i = 0; i < 5; ++i) {
        auto *slot = new QLabel;
        slot->setTextFormat(Qt::PlainText);
        slot->setAlignment(Qt::AlignCenter);
        slot->setFrameShape(QFrame::StyledPanel);
        slot->setSizePolicy(QSizePolicy::Ignored, QSizePolicy::Preferred);
        row->addWidget(slot, 1);
        tape.append(slot);
    }
    stack->addLayout(row);
    auto *board = new Board;
    stack->addWidget(board, 1);
    status->setTextFormat(Qt::PlainText);
    stack->addWidget(status);

    QSettings settings;
    auto *layouts = window.menuBar()->addMenu("Layout");
    QActionGroup group(layouts);
    const QString automatic = "Match Connected Board";
    const QString saved = settings.value("layout", automatic).toString();
    for (QString name : QStringList{automatic, "Default Steno", "The Uni", "The Polyglot", "The Asterisk"}) {
        auto *action = layouts->addAction(name);
        group.addAction(action);
        action->setCheckable(true);
        action->setChecked(name == saved);
        QObject::connect(action, &QAction::triggered, &window, [&, name] {
            settings.setValue("layout", name);
            viewer_layout(driver, name.toUtf8().constData());
        });
    }
    viewer_layout(driver, saved.toUtf8().constData());

    QSystemTrayIcon tray(QIcon::fromTheme("input-keyboard", app.style()->standardIcon(QStyle::SP_ComputerIcon)));
    QMenu menu;
    auto showWindow = [&] { window.showNormal(); window.raise(); window.activateWindow(); };
    menu.addAction("Show Viewer", &window, showWindow);
    menu.addAction("Quit", &app, &QCoreApplication::quit);
    tray.setContextMenu(&menu);
    QObject::connect(&tray, &QSystemTrayIcon::activated, &window, [&](auto reason) {
        if (reason == QSystemTrayIcon::Trigger) {
            if (window.isVisible()) window.hide(); else showWindow();
        }
    });
    tray.show();
    QTimer timer;
    QObject::connect(&timer, &QTimer::timeout, &window, [&] {
        if (window.isHidden() && !QSystemTrayIcon::isSystemTrayAvailable()) window.show();
        char *json = viewer_poll(driver);
        if (!json) return;
        auto state = QJsonDocument::fromJson(json).object();
        std::free(json);
        board->display(state);
        status->setText(state["status"].toString());
        tray.setToolTip(status->text());
        auto strokes = state["tape"].toArray();
        for (int i = 0; i < tape.size(); ++i) tape[i]->setText(strokes.at(i).toString());
    });
    timer.start(16);
    window.resize(620, 330);
    window.show();
    int result = app.exec();
    viewer_close(driver);
    return result;
}
