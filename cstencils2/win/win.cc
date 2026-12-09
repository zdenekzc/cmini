
#include "win.h"

#include <QApplication>
#include <QFileDialog>
#include <QFontDialog>
#include <QTextStream>
#include <QMessageBox>
#include <QStatusBar>
#include <QFont>
#include <QColor>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QTemporaryFile>
#include <QTextCharFormat>
#include <QTextCursor>
#include <QTreeWidget>
#include <QTableWidget>
#include <QHeaderView>
#include <QStringList>

#include <setjmp.h>
#include <stdio.h>
#include <unistd.h>

#include "str.h"
#include "inf.h"
#include "code.h"

#include <string>
using std::string;

#include <sstream>

/******************************* MAIN WINDOW ******************************/

MainWindow::MainWindow (QWidget *parent) :
    QMainWindow (parent),
    Ui::MainWindow ()
{
    setupUi (this);

    hsplitter->setStretchFactor (0, 1);
    hsplitter->setStretchFactor (1, 3);
    hsplitter->setStretchFactor (2, 1);

    vsplitter->setStretchFactor (0, 5);
    vsplitter->setStretchFactor (0, 1);

    prop->setColumnCount (2);
    prop->setHorizontalHeaderLabels (QStringList () << "Attribute" << "Value");
    prop->setEditTriggers (QAbstractItemView::NoEditTriggers);
    connect (tree, &QTreeWidget::currentItemChanged, this, &MainWindow::showProps);

    // zalozky z .ui jsou jen navrh: soubory se oteviraji v jejich vlastnich zalozkach
    tabs->removeTab (1);
    QWidget * page = tabs->widget (0);
    tabs->removeTab (0);
    delete page;

    openSource ("example/list.t");
}

MainWindow::~MainWindow()
{
}

void MainWindow::readFile (QString fileName)
{
    openSource (fileName);
}

/* soubor se otevre v nove zalozce (nebo se vybere jiz otevrena zalozka) */
void MainWindow::openSource (QString fileName, int line, int col)
{
    QFileInfo fi (fileName);
    QString fullName = fi.absoluteFilePath ();
    QTextEdit * edit = nullptr;
    if (editors.contains (fullName))
    {
        edit = editors [fullName];
    }
    else
    {
        QFile file (fullName);
        if (! file.open (QFile::ReadOnly | QFile::Text))
        {
            setStatus ("Error: cannot open " + fullName);
            return;
        }
        QTextStream stream (&file);
        edit = new QTextEdit;
        editors [fullName] = edit;
        tabs->addTab (edit, fi.fileName ());
        edit->setLineWrapMode (QTextEdit::NoWrap);
        edit->setPlainText (stream.readAll ());
        file.close ();
    }
    tabs->setCurrentWidget (edit);

    if (line > 0)
    {
        QTextCursor cursor = edit->textCursor ();

        cursor.movePosition (QTextCursor::Start);
        cursor.movePosition (QTextCursor::Down, QTextCursor::MoveAnchor, line-1);

        if (col > 0)
        {
            cursor.movePosition (QTextCursor::Right, QTextCursor::MoveAnchor, col-1);
            // select to the end of line
            cursor.movePosition (QTextCursor::EndOfLine, QTextCursor::KeepAnchor);
        }
        else
        {
            // select line
            cursor.movePosition (QTextCursor::Down, QTextCursor::KeepAnchor, 1);
        }

        edit->setTextCursor (cursor);
        edit->ensureCursorVisible ();
    }
}

/* zavre zalozku se stejnym souborem (pokud je otevrena) a otevre soubor znovu;
   pouziva se pro soubory, ktere prave vygeneroval preklad */
void MainWindow::reloadSource (QString fileName)
{
    QString fullName = QFileInfo (fileName).absoluteFilePath ();
    if (editors.contains (fullName))
    {
        QTextEdit * old = editors.take (fullName);
        tabs->removeTab (tabs->indexOf (old));
        delete old;
    }
    openSource (fileName);
}

/* zalozka "AST" (jen pro cteni) se vytvori jednou a pri dalsim Run se znovu naplni */
void MainWindow::showAst (QString text)
{
    if (astView == nullptr)
    {
        astView = new QTextEdit;
        astView->setReadOnly (true);
        astView->setLineWrapMode (QTextEdit::NoWrap);
    }
    if (tabs->indexOf (astView) < 0)
        tabs->addTab (astView, "AST");
    astView->setPlainText (text);
    tabs->setCurrentWidget (astView);
}

static void addPropRow (QTableWidget * table, const string & name, const string & value)
{
    int row = table->rowCount ();
    table->insertRow (row);
    table->setItem (row, 0, new QTableWidgetItem (QString::fromStdString (name)));
    table->setItem (row, 1, new QTableWidgetItem (QString::fromStdString (value)));
}

/* po kliknuti na uzel stromu se do tabulky prop vypisou jeho vlastnosti */
void MainWindow::showProps (QTreeWidgetItem * current, QTreeWidgetItem * previous)
{
    Q_UNUSED (previous);
    prop->setRowCount (0);
    if (current == nullptr)
        return;

    Element * elem = reinterpret_cast <Element *> (quintptr (current->data (0, Qt::UserRole).toULongLong ()));
    addPropRow (prop, "Type", elem->getTypeName ());
    addPropRow (prop, "Name", elem->Name);
    for (Field * field = elem->getFirstField (); field != nullptr; field = field->getNextField ())
    {
        string value = field->getText ();
        if (value != "???")
            addPropRow (prop, field->getName (), value);
    }

    // TextItem: Code is a plain member, not a field; newlines are shown escaped
    TextItem * text = dynamic_cast <TextItem *> (elem);
    if (text != nullptr)
    {
        string code;
        for (char ch : text->Code)
        {
            if (ch == '\n')
                code += "\\n";
            else
                code += ch;
        }
        addPropRow (prop, "Code", code);
    }
    prop->resizeColumnsToContents ();
}

QTextEdit * MainWindow::currentEditor ()
{
    return dynamic_cast <QTextEdit *> (tabs->currentWidget ());
}

QString MainWindow::currentFileName ()
{
    QTextEdit * edit = currentEditor ();
    QMapIterator <QString, QTextEdit *> iter (editors);
    while (iter.hasNext ())
    {
        iter.next ();
        if (iter.value () == edit)
            return iter.key ();
    }
    return "";
}

void MainWindow::setStatus (QString txt)
{
    statusBar()->showMessage (txt);
}

void MainWindow::on_actionOpen_triggered ()
{
    QString fileName = QFileDialog::getOpenFileName (this);
    if (fileName != "")
        readFile (fileName);
}

void MainWindow::on_actionSave_triggered()
{
    QString fileName = QFileDialog::getSaveFileName (this);
    QTextEdit * edit = currentEditor ();
    if (fileName != "" && edit != nullptr)
    {
       QFile file (fileName);
       if (file.open (QFile::ReadWrite))
       {
          QTextStream stream (&file);
          QString text = edit->toPlainText ();
          stream << text;
          file.close ();
       }
    }

}

void MainWindow::on_actionFont_triggered()
{
    bool ok;
    QFont f = QFontDialog::getFont (&ok, font (), this);
    if (ok)
    {
        setFont (f);
    }
}

void MainWindow::on_actionClearOutput_triggered()
{
    info->clear();
}

/********************************* TRANSLATE ******************************/

/* stejny postup jako main v main-code.cc (list.t => list.hpp, list.cpp),
   vstup je text z editoru; chyby se hlasi longjmp (utils/inf.cc) */

/* uzel stromu Element: text = <typ> jmeno; ukazatel na Element je v polozce (Qt::UserRole).
   Projekt se nemaze (zustava v pameti), ukazatele tedy zustavaji platne */
static void addTreeItem (QTreeWidget * tree, QTreeWidgetItem * parent, Element * elem)
{
   QString text = "<" + QString::fromStdString (elem->getTypeName ()) + ">";
   if (! elem->Name.empty ())
      text += " " + QString::fromStdString (elem->Name);

   QTreeWidgetItem * item = parent != nullptr ? new QTreeWidgetItem (parent) : new QTreeWidgetItem (tree);
   item->setText (0, text);
   item->setData (0, Qt::UserRole, qulonglong (reinterpret_cast <quintptr> (elem)));

   for (Element * child = elem->getFirstElem (); child != nullptr; child = child->getNextElem ())
      addTreeItem (tree, item, child);
}

/* textova podoba stromu Element: typ, jmeno a neprazdne hodnoty poli;
   potomci jsou odsazeni (Project => Module => Class => Attr ...) */
static void dumpElement (Element * elem, int depth, string & out)
{
   out += string (depth * 2, ' ') + '<' + elem->getTypeName () + '>';
   if (! elem->Name.empty ())
      out += " " + elem->Name;
   out += "\n";

   for (Field * field = elem->getFirstField (); field != nullptr; field = field->getNextField ())
   {
      string value = field->getText ();
      if (! value.empty () && value != "???")
         out += string (depth * 2 + 4, ' ') + field->getName () + " = " + value + "\n";
   }

   for (Element * item = elem->getFirstElem (); item != nullptr; item = item->getNextElem ())
      dumpElement (item, depth + 1, out);
}

static void showTree (QTreeWidget * tree, Element * root)
{
   tree->clear ();
   if (root != nullptr)
   {
      addTreeItem (tree, nullptr, root);
      tree->expandToDepth (2);
   }
}

static void translateModule (const string & text, const string & inp_name, const string & out_dir, Element * & root)
{
   string base = removePath (inp_name);
   string::size_type dot = base.rfind ('.');
   if (dot != string::npos && dot > 0)
      base = base.substr (0, dot);

   Project * project = new Project;
   root = project;
   project->inp_name = inp_name;
   project->header_name = base + ".hpp";
   project->code_name = base + ".cpp";
   project->output_directory = out_dir;

   Module * module = new Module;
   project->add (module);

   module->source_file_name = project->inp_name;
   module->header_name = addSubdir (project->output_directory, project->header_name);
   module->code_name = addSubdir (project->output_directory, project->code_name);

   EnvInput & io = project->input;
   io.openString (text);
   io.getToken ();
   module->readSource (io);
   io.checkEnd ();
   io.close ();

   module->Compile ();
   module->writeInterface ();
   module->writeImplementation ();
}

/* true => preklad O.K.; jinak msg obsahuje chybovou zpravu */
static bool translateText (const string & text, const string & inp_name,
                           const string & out_dir, string & msg, Element * & root)
{
   error_jump_ready = true;
   if (setjmp (error_jump) == 0)
   {
      translateModule (text, inp_name, out_dir, root);
      error_jump_ready = false;
      return true;
   }
   error_jump_ready = false;
   msg = last_error_msg;
   return false;
}

void MainWindow::on_actionRun_triggered()
{
    const QString outDir = "_output/cstencils";
    QDir ().mkpath (outDir);

    // prekladame zdrojovy .t soubor; kdyz je aktualni zalozka vygenerovany soubor,
    // pouzije se posledni prelozeny .t soubor
    QString src = currentFileName ();
    if (! src.endsWith (".t"))
        src = lastSource;
    if (! editors.contains (src))
    {
        setStatus ("Error: no .t file to translate");
        return;
    }
    lastSource = src;
    QTextEdit * edit = editors [src];
    string text = edit->toPlainText ().toUtf8 ().constData ();
    string inpName = src.toUtf8 ().constData ();
    string msg;
    Element * root = nullptr;

    // zpravy prekladace jdou na stderr: presmerujeme ho do docasneho souboru
    QTemporaryFile log;
    if (! log.open ())
    {
        setStatus ("Error: cannot create log file");
        return;
    }
    fflush (stderr);
    int saved = dup (2);
    dup2 (log.handle (), 2);

    bool ok = translateText (text, inpName, outDir.toStdString (), msg, root);

    fflush (stderr);
    dup2 (saved, 2);
    ::close (saved);

    log.seek (0);
    QString output = QString::fromUtf8 (log.readAll ());
    log.close ();

    info->clear ();
    if (ok)
    {
        info->setPlainText (output);
        setStatus ("O.K.: " + outDir);

        // vygenerovane soubory otevrit v zalozkach
        QString base = QFileInfo (QString::fromUtf8 (inpName.c_str ())).completeBaseName ();
        reloadSource (outDir + "/" + base + ".hpp");
        reloadSource (outDir + "/" + base + ".cpp");

        // strom AST: textova zalozka "AST" a prohlizec stromu (vlevo);
        // vlastnosti vybraneho uzlu v tabulce prop
        string ast;
        if (root != nullptr)
            dumpElement (root, 0, ast);
        showAst (QString::fromUtf8 (ast.c_str ()));
        showTree (tree, root);
    }
    else
    {
        // chybova zprava: jednou, cervene (pokud ji log jeste neobsahuje, pripoji se)
        QString errText = QString::fromStdString (msg);
        if (! output.contains (errText))
            output += (output.isEmpty () ? "" : "\n") + errText;
        QTextCharFormat format;
        format.setForeground (Qt::red);
        info->textCursor ().insertText (output, format);
        setStatus ("Error: " + QString::fromStdString (msg));
    }
}

void MainWindow::on_actionQuit_triggered ()
{
    close ();
}

/******************************* SHOW ERROR *******************************/

class CompilerException : public std::exception
{
   private:
      string msg;

   public:
      CompilerException (const string p_msg) throw () :
         msg (p_msg)
      {
         /* nothing */
      }

      virtual ~ CompilerException () throw ()
      {
      }

      virtual const char * what () const throw ()
      {
         string txt = "CompilerException: " + msg;
         return txt.c_str ();
      }
};

/********************************** MAIN **********************************/

int main (int argc, char *argv[])
{
    QApplication a (argc, argv);
    set_prog_name ("code");
    set_error_handlers ();
    elem_init (); // init code library
    code_init ();
    MainWindow * win = new MainWindow ();
    win->show ();
    return a.exec();
}



