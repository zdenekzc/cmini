#ifndef MAIN_H
#define MAIN_H

#include "ui_win.h"
#include <QMainWindow>
#include <QMap>
#include <QString>
#include <QTextEdit>

class QTreeWidgetItem;

namespace Ui
{
   class MainWidow;
}

struct Object;

class MainWindow : public QMainWindow, public Ui::MainWindow
{
Q_OBJECT

public:
    explicit MainWindow (QWidget *parent = 0);
    ~MainWindow();
    void readFile (QString fileName);
    void openSource (QString fileName, int line = 0, int col = 0); // open in its own tab (or select it)
    void reloadSource (QString fileName); // reopen the file (fresh content from disk)
    QTextEdit * currentEditor ();
    QString currentFileName ();
    void setStatus (QString msg);

private slots:
    void on_actionFont_triggered ();
    void on_actionQuit_triggered();
    void on_actionOpen_triggered();
    void on_actionSave_triggered();
    void on_actionClearOutput_triggered();
    void on_actionRun_triggered();
    void showProps (QTreeWidgetItem * current, QTreeWidgetItem * previous); // attributes of the tree node into prop
private:
    void showAst (QString text); // show the element tree as text in the "AST" tab
    QMap <QString, QTextEdit*> editors; // absolute file name => editor in its tab
    QString lastSource; // last .t file translated by Run
    QTextEdit * astView = nullptr; // read-only "AST" tab (created on first use)
};

#endif // MAIN_H
