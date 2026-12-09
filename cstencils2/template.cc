/* template.cc - template-driven code generation (stencil files)

   cmini version: Sequence and Dictionary (built into cmini, for g++
   utils/containers.h) instead of vector and map, no std::min, no
   string (n, c), no default argument of a class type */

#include <ctype.h>
#include <cstdio> // fopen
#include <cstdlib> // getenv

#include "template.h"
#include "str.h"
#include "inf.h"

OPEN_NAMESPACE

static size_t minSize (size_t a, size_t b)
{
   return a < b ? a : b;
}

static string spaces (size_t n)
{
   string result = "";
   for (size_t i = 0; i < n; i++)
      result = result + ' ';
   return result;
}

static TemplateLines no_prefix; // empty prefix of evalInto

/********************************** MODULE ************************************/

TemplateSet * Module::getTemplates ()
{
   if (templates == NULL)
      templates = new TemplateSet;
   return templates;
}

Module::~ Module ()
{
   delete templates;
}

/******************************** TEMPLATE BODY *******************************/

TemplateLines * TemplateBody::findSection (string name)
{
   TemplateSection * sec = sections.get (name);
   return (sec == NULL) ? NULL : & sec->lines;
}

bool TemplateBody::hasCode (string name)
{
   TemplateLines * lines = findSection (name);
   return lines != NULL && ! lines->empty ();
}

/******************************** TEMPLATE SET ********************************/

void TemplateSet::setSubst (string name, string value)
{
   subst.store (name, value);
}

string TemplateSet::getSubst (string name, string default_value)
{
   return subst.contains (name) ? subst.get (name) : default_value;
}

TemplateBody * TemplateSet::findType (string name)
{
   return type_templates.get (name);
}

TemplateBody * TemplateSet::findFunc (string name)
{
   return func_templates.get (name);
}

TemplateBody * TemplateSet::typeBody (string name)
{
   TemplateBody * body = type_templates.get (name);
   if (body == NULL)
   {
      body = new TemplateBody;
      type_templates.store (name, body);
   }
   return body;
}

TemplateBody * TemplateSet::funcBody (string name)
{
   TemplateBody * body = func_templates.get (name);
   if (body == NULL)
   {
      body = new TemplateBody;
      func_templates.store (name, body);
   }
   return body;
}

/*********************************** READING **********************************/
/* statement bodies are read as raw text lines; the tokens are put together
   with their original spacing (reportSpaces, reportEol); the lines keep
   their relative indentation — it is recreated during the output */

static void readBodyLines (EnvInput & io, TemplateLines & lines)
{
   EnvOptions save;
   io.saveOptions (save);
   io.opt.reportSpaces = true;
   io.opt.reportEol = true;

   io.checkSeparator ('{');

   int level = 1;
   string line = "";

   while (level > 0)
   {
      if (io.isSeparator ('{'))
      {
         level++;
         line = line + "{";
      }
      else if (io.isSeparator ('}'))
      {
         level--;
         if (level == 0)
            break;
         line = line + "}";
      }
      else if (io.isEol ())
      {
         lines.add (trimRight (line));
         line = "";
      }
      else if (io.isSpace ())
      {
         line = line + io.tokenTxt; // whole run of white spaces
      }
      else
      {
         line = line + io.tokenTxt;
      }

      io.getToken ();
   }

   if (trimRight (line) != "")
      lines.add (trimRight (line));

   io.restoreOptions (save);
   io.checkSeparator ('}');
}

void readSubstStatement (EnvInput & io, Module * module)
{
   if (module->templates == NULL)
      module->templates = new TemplateSet;

   io.checkSeparator ('{');

   while (! io.isSeparator ('}'))
   {
      string name = io.readIdent ();
      io.checkSeparator ('=');

      string value;
      if (io.isString ())
         value = io.readString ();
      else
         value = io.readIdent ();

      if (io.isSeparator (';'))
         io.getToken ();

      module->templates->setSubst (name, value);
   }

   io.checkSeparator ('}');
}

static void readSections (EnvInput & io, TemplateBody * body)
{
   io.checkSeparator ('{');

   while (! io.isSeparator ('}'))
   {
      string name = io.readIdent ();

      TemplateLines lines;
      readBodyLines (io, lines);

      // remove empty lines at the beginning and at the end
      int first = 0;
      while (first < lines.size () && trim (lines [first]) == "")
         first++;
      if (first > 0)
      {
         TemplateLines rest;
         for (int k = first; k < lines.size (); k++)
            rest.add (lines [k]);
         lines = rest;
      }
      while (! lines.empty () && trim (lines [lines.size ()-1]) == "")
         lines.pop ();

      TemplateSection * sec = new TemplateSection;
      sec->lines = lines;
      body->sections.store (name, sec);

      if (getenv ("STENCIL_DEBUG") != NULL)
      {
         printf ("--- section %s ---\n", name.c_str ());
         for (size_t k = 0; k < lines.size (); k++)
            printf ("%3d |%s|\n", (int) k, lines [k].c_str ());
      }
   }

   io.checkSeparator ('}');
}

void readTypeStatement (EnvInput & io, Module * module)
{
   if (module->templates == NULL)
      module->templates = new TemplateSet;

   string name = io.readIdent ();

   readSections (io, module->templates->typeBody (name));
}

void readFuncStatement (EnvInput & io, Module * module)
{
   if (module->templates == NULL)
      module->templates = new TemplateSet;

   string name = io.readIdent ();

   if (io.isSeparator ('('))
   {
      io.getToken ();
      string kind = io.readIdent ();
      io.readIdent (); // formal parameter of the template (cls, lst, ...)
      io.checkSeparator (')');

      module->templates->func_kind.store (name, kind);
   }

   readSections (io, module->templates->funcBody (name));
}

static bool fileOpenable (string file_name)
{
   FILE * f = fopen (file_name.c_str (), "rb");
   if (f == NULL)
      return false;
   fclose (f);
   return true;
}

void readStencilStatement (EnvInput & io, Module * module)
{
   string file_name = io.readString ();

   if (io.isSeparator (';'))
      io.getToken ();

   // the file name is relative to the source file directory
   if (module->source_file_name != "")
   {
      string source_dir = extractPath (module->source_file_name);
      if (source_dir != "" &&
          ! fileOpenable (file_name) &&
          fileOpenable (addSubdir (source_dir, file_name)))
         file_name = addSubdir (source_dir, file_name);
   }

   if (module->templates == NULL)
      module->templates = new TemplateSet;

   EnvInput stencil_io;
   stencil_io.open (file_name);
   stencil_io.getToken (); // read first token

   stencil_io.checkIdent ("module");
   if (stencil_io.isIdentToken ())
      stencil_io.getToken (); // module name
   stencil_io.checkSeparator ('{');

   while (! stencil_io.isSeparator ('}'))
   {
      if (stencil_io.isIdent ("subst"))
      {
         stencil_io.getToken ();
         readSubstStatement (stencil_io, module);
      }
      else if (stencil_io.isIdent ("type"))
      {
         stencil_io.getToken ();
         readTypeStatement (stencil_io, module);
      }
      else if (stencil_io.isIdent ("func"))
      {
         stencil_io.getToken ();
         readFuncStatement (stencil_io, module);
      }
      else
      {
         error ("Unknown statement in stencil file: " + stencil_io.tokenTxt);
      }
   }

   stencil_io.checkSeparator ('}');

   stencil_io.checkEnd ();
   stencil_io.close ();
}

/********************************** EVALUATOR *********************************/

/* substitution of $Name and ${Name} in one line of template text */

static string substText (string text, Dictionary <string, string> & vars)
{
   string result = "";

   size_t i = 0;
   while (i < text.size ())
   {
      char c = text [i];

      if (c != '$')
      {
         result = result + c;
         i++;
         continue;
      }

      // '$'
      if (i+1 < text.size () && text [i+1] == '$') // $$ -> literal $
      {
         result = result + '$';
         i += 2;
         continue;
      }

      string name;
      size_t j;

      if (i+1 < text.size () && text [i+1] == '{')
      {
         size_t end = text.find ('}', i+2);
         if (end == string::npos)
            error ("Missing } after ${ in template");
         name = text.substr (i+2, end - i - 2);
         j = end + 1;
      }
      else
      {
         j = i + 1;
         while (j < text.size () && (isalnum (text [j]) || text [j] == '_'))
            j++;
         name = text.substr (i+1, j - i - 1);
         if (name == "")
         {
            result = result + '$'; // lone $ stays as it is
            i++;
            continue;
         }
      }

      if (! vars.contains (name))
         error ("Unknown substitution variable: $" + name);

      result = result + vars.get (name);
      i = j;
   }

   return result;
}

/* ---------------------------------------------------------------------- */

static string indentOf (const string & line)
// leading spaces of the line
{
   size_t p = 0;
   while (p < line.size () && line [p] == ' ') p++;
   return line.substr (0, p);
}

static size_t spaceCount (const string & line)
{
   return indentOf (line).size ();
}

/* finds the line with the closing brace of a template block;
   character and string literals are skipped */

static size_t findBlockEnd (const TemplateLines & lines, size_t from, size_t to)
{
   int depth = 0;
   bool started = false;

   for (size_t k = from; k < to; k++)
   {
      string s = lines.get (k);

      bool in_str = false;
      bool in_chr = false;

      for (size_t p = 0; p < s.size (); p++)
      {
         char c = s [p];

         if (in_str)
         {
            if (c == '\\') p++;
            else if (c == '"') in_str = false;
            continue;
         }
         if (in_chr)
         {
            if (c == '\\') p++;
            else if (c == '\'') in_chr = false;
            continue;
         }

         if (c == '"') { in_str = true; continue; }
         if (c == '\'') { in_chr = true; continue; }

         if (c == '{') { depth++; started = true; }
         else if (c == '}')
         {
            depth--;
            if (started && depth == 0)
               return k;
         }
      }
   }

   error ("Unbalanced braces in template");
   return to;
}

class Evaluator
{
   public:
      Module * module;
      Element * out;                 // generated lines are added here
      Dictionary <string, string> vars;      // substitution variables
      Class * cls;                   // current class (for @attr and @list loops)
      EnumType * enum_type;          // for the @value loop
      bool pending_else;             // connect the next line with "else"
      string pending_else_indent;    // indentation of the pending "else"

   public:
      Evaluator () :
         module (NULL),
         out (NULL),
         cls (NULL),
         enum_type (NULL),
         pending_else (false)
      { }

      void eval (const TemplateLines & lines, size_t from, size_t to);
      void evalLoop (string name, const TemplateLines & body);
      void splice (string section, string opener_indent); // @call

      void emitLine (string line);
};

/* ---------------------------------------------------------------------- */

void Evaluator::emitLine (string line)
{
   string t = trimRight (substText (line, vars));

   if (trim (t) == "")
   {
      out->putLn ("");
      return;
   }

   if (pending_else)
   {
      t = pending_else_indent + "else " + trimLeft (t);
      pending_else = false;
   }

   out->putLn (t);
}

void Evaluator::eval (const TemplateLines & lines, size_t from, size_t to)
{
   size_t i = from;
   while (i < to)
   {
      string line = lines.get (i);
      string content = trimLeft (trimRight (line));

      // loop directives

      string loop_name = "";
      if (content == "@attr") loop_name = "attr";
      else if (content == "@list") loop_name = "list";
      else if (content == "@listof") loop_name = "listof";
      else if (content == "@value") loop_name = "value";

      if (loop_name != "")
      {
         // the block starts on the next line with "{"
         size_t open_line = i + 1;
         if (open_line >= to || trim (lines.get (open_line)) != "{")
            error (string ("{") + " expected after @" + loop_name);

         size_t close_line = findBlockEnd (lines, open_line, to);

         // the body is dedented to the block start and indented
         // to the position of the @ directive

         TemplateLines body;
         size_t min_indent = string::npos;
         for (size_t k = open_line + 1; k < close_line; k++)
            if (trim (lines.get (k)) != "")
               min_indent = minSize (min_indent, spaceCount (lines.get (k)));
         if (min_indent == string::npos)
            min_indent = 0;

         string opener_indent = indentOf (line);
         for (size_t k = open_line + 1; k < close_line; k++)
         {
            if (trim (lines.get (k)) == "")
               body.add ("");
            else
               body.add (opener_indent +
                               lines.get (k).substr (min_indent));
         }

         evalLoop (loop_name, body);
         i = close_line + 1;
         continue;
      }

      // type template call

      if (content.substr (0, 5) == "@call")
      {
         string section = trim (content.substr (5));
         if (section.find (' ') != string::npos)
            section = trim (section.substr (0, section.find (' ')));
         splice (section, indentOf (line));
         i++;
         continue;
      }

      // dangling else connects with the next generated line
      // (only when the else is the last line of the loop body)

      if (content == "else")
      {
         bool last = true;
         for (size_t k = i + 1; k < to; k++)
            if (trim (lines.get (k)) != "")
            {
               last = false;
               break;
            }

         if (last)
         {
            pending_else = true;
            pending_else_indent = indentOf (line);
            i++;
            continue;
         }

         emitLine (line);
         i++;
         continue;
      }

      emitLine (line);
      i++;
   }
}

/* ---------------------------------------------------------------------- */

static string classifyType (Module * module, string type)
// kind of the attribute type used for the type template lookup
{
   if (type == "bool") return "bool";
   if (type == "short" || type == "int" || type == "long") return "int";
   if (type == "string") return "string";

   if (module->searchEnum (type) != NULL) return "enum";

   if (type.size () > 2 && type.substr (type.size () - 2) == " *")
   {
      string base = trim (type.substr (0, type.size () - 2));
      if (module->searchClass (base) != NULL) return "pointer";
   }

   return ""; // no type template
}

void Evaluator::splice (string section, string opener_indent)
{
   string kind = "";

   if (vars.contains ("Kind"))
      kind = vars.get ("Kind");

   if (kind == "")
      return;

   TemplateBody * body = module->templates->findType (kind);
   if (body == NULL)
      return;

   TemplateLines * lines = body->findSection (section);
   if (lines == NULL || lines->empty ())
      return;

   // dedent the section to its first line and indent it
   // to the position of the @call directive

   TemplateLines dedented;
   size_t min_indent = string::npos;
   for (size_t k = 0; k < lines->size (); k++)
      if (trim ((* lines) [k]) != "")
         min_indent = minSize (min_indent, spaceCount ((* lines) [k]));
   if (min_indent == string::npos)
      min_indent = 0;

   for (size_t k = 0; k < lines->size (); k++)
   {
      if (trim ((* lines) [k]) == "")
         dedented.add ("");
      else
         dedented.add (opener_indent + (* lines) [k].substr (min_indent));
   }

   eval (dedented, 0, dedented.size ());
}

static void setListVars (Dictionary <string, string> & vars, List * list)
// substitution variables of one list (names of members and methods)
{
   vars ["Attr"] = list->Name;
   vars ["Type"] = list->element;
   vars ["Kind"] = "list";

   if (list->Suffix1 != "") vars ["Item"] = list->Suffix1;
   if (list->Suffix2 != "") vars ["Items"] = list->Suffix2;
   if (list->Up != "")
   {
      vars ["Up"] = list->Up;
      vars ["Owner"] = firstUpperCase (list->Up);
   }
}

void Evaluator::evalLoop (string name, const TemplateLines & body)
{
   if (name == "value")
   {
      if (enum_type == NULL)
         error ("@value used outside of an enum template");

      EnumItem * item = enum_type->getFirstItem ();
      while (item != NULL)
      {
         vars ["Value"] = item->Name;
         eval (body, 0, body.size ());
         item = item->getNextItem ();
      }
      return;
   }

   if (cls == NULL)
      error ("@" + name + " used outside of a class template");

   if (name == "attr")
   {
      Attr * attr = cls->getFirstAttr ();
      while (attr != NULL)
      {
         if (attr->Name != "" && ! attr->no_variable)
         {
            vars ["Attr"] = attr->Name;
            vars ["AttrUp"] = firstUpperCase (attr->Name); // for method names
            vars ["Type"] = attr->Type;
            vars ["Kind"] = classifyType (module, attr->Type);

            eval (body, 0, body.size ());
         }
         attr = attr->getNextAttr ();
      }
      return;
   }

   if (name == "list" || name == "listof")
   {
      // "list"    - the lists declared in the class
      // "listof"  - the lists of the module whose element is the class

      Class * owner_cls = cls;
      bool first = true;

      while (owner_cls != NULL)
      {
         List * list = owner_cls->getFirstList ();
         while (list != NULL)
         {
            bool applies = list->Name != "" && list->elementCls () != NULL &&
                           (name == "list" || list->elementCls () == cls);

            if (applies)
            {
               setListVars (vars, list);

               eval (body, 0, body.size ());
            }
            list = list->getNextList ();
         }

         if (name == "list")
            break; // only the lists of the class itself

         owner_cls = first ? module->getFirstClass () : owner_cls->getNextClass ();
         first = false;
      }
      return;
   }

   error ("Unknown loop directive: @" + name);
}

/* ---------------------------------------------------------------------- */

static void evalInto (Element * out, TemplateBody * body, string section,
                      Dictionary <string, string> & vars, Module * module,
                      Class * cls, EnumType * enum_type,
                      const TemplateLines & prefix)
// evaluate one template section into an output element;
// the prefix lines are put at the beginning (e.g. the parent method call)
{
   TemplateLines * lines = body->findSection (section);
   if (lines == NULL || lines->empty ())
      return;

   // dedent the section to its first line
   TemplateLines dedented;
   size_t min_indent = string::npos;
   for (size_t k = 0; k < lines->size (); k++)
      if (trim ((* lines) [k]) != "")
         min_indent = minSize (min_indent, spaceCount ((* lines) [k]));
   if (min_indent == string::npos)
      min_indent = 0;

   for (size_t k = 0; k < lines->size (); k++)
   {
      if (trim ((* lines) [k]) == "")
         dedented.add ("");
      else
         dedented.add ((* lines) [k].substr (min_indent));
   }

   Evaluator ev;
   ev.module = module;
   ev.out = out;
   ev.vars = vars;
   ev.cls = cls;
   ev.enum_type = enum_type;

   for (size_t k = 0; k < prefix.size (); k++)
      ev.emitLine (prefix.get (k));

   ev.eval (dedented, 0, dedented.size ());
}

/******************************** GENERATION **********************************/

static void addFuncTemplate (Module * module, TemplateBody * body,
                             Dictionary <string, string> & vars, int group,
                             Class * cls, EnumType * enum_type)
// module-level function template (decl into the header, impl into the code)
{
   if (body->hasCode ("decl"))
   {
      SimpleDecl * decl = new SimpleDecl;
      decl->Kind = intf;
      decl->Group = group;
      module->add (decl);
      evalInto (decl, body, "decl", vars, module, cls, enum_type, no_prefix);
   }

   if (body->hasCode ("impl"))
   {
      SimpleDecl * code = new SimpleDecl;
      code->Kind = impl;
      code->Group = group;
      module->add (code);
      evalInto (code, body, "impl", vars, module, cls, enum_type, no_prefix);
      code->emptyLine (); // blank line after the generated functions
   }
}

static void addMemberVar (Class * cls, string line, int group, bool public_var)
// one line of the members section: <type...> <name> ;
// (e.g. "TItem * prevItem ;") is converted into a Var element
{
   // split into tokens

   TemplateLines tok;
   size_t p = 0;
   while (p < line.size ())
   {
      while (p < line.size () && line [p] == ' ') p++;
      if (p >= line.size ()) break;
      size_t start = p;
      while (p < line.size () && line [p] != ' ') p++;
      tok.add (line.substr (start, p - start));
   }

   if (tok.size () < 2)
      error ("Bad member declaration in template: " + line);

   // remove trailing ';'
   string last = tok [tok.size ()-1];
   if (last == ";")
      tok.pop ();
   else if (last.size () > 1 && last [last.size ()-1] == ';')
      tok [tok.size ()-1] = last.substr (0, last.size ()-1);
   else
      error ("Missing ; in member declaration: " + line);

   if (tok.size () < 2)
      error ("Bad member declaration in template: " + line);

   string name = tok [tok.size ()-1];
   string type = "";
   for (size_t i = 0; i + 1 < tok.size (); i++)
   {
      if (i > 0) type = type + " ";
      type = type + tok [i];
   }

   Var * var = new Var;
   var->Type = type;
   var->Name = name;
   var->Init = "NULL";
   var->access = public_var ? PublicAccess : PrivateAccess;
   var->Group = group;

   cls->add (var);
}

static bool isAccessLabel (const string & line, Access & acs)
// "public:", "protected:" or "private:" on a line of a class declaration
{
   string t = trim (line);

   if (t == "public:")    { acs = PublicAccess;    return true; }
   if (t == "protected:") { acs = ProtectedAccess; return true; }
   if (t == "private:")   { acs = PrivateAccess;   return true; }

   return false;
}

static void addDeclSection (Class * cls, TemplateLines * lines,
                            Dictionary <string, string> & vars, Module * module,
                            Class * eval_cls, int group)
// the decl section of a class template; "public:", "protected:" and
// "private:" lines split the section into separate declarations —
// the access labels are then written by the class itself
{
   Access acs = PublicAccess;
   SimpleDecl * decl = NULL;

   // dedent according to the content lines (not the access labels)

   size_t min_indent = string::npos;
   for (size_t k = 0; k < lines->size (); k++)
   {
      Access label_access;
      if (trim ((* lines) [k]) == "" ||
          isAccessLabel ((* lines) [k], label_access))
         continue;
      min_indent = minSize (min_indent, spaceCount ((* lines) [k]));
   }
   if (min_indent == string::npos)
      min_indent = 0;

   for (size_t k = 0; k < lines->size (); k++)
   {
      string line = (* lines) [k];

      Access label_access;
      if (isAccessLabel (line, label_access))
      {
         decl = NULL; // the next line starts a new declaration
         acs = label_access;
         continue;
      }

      if (trim (line) == "")
         continue;

      if (decl == NULL)
      {
         decl = new SimpleDecl;
         decl->Kind = intf;
         decl->Group = group;
         decl->access = acs;
         cls->add (decl);
      }

      string content = spaces (spaceCount (line) > min_indent ?
                               spaceCount (line) - min_indent : 0) +
                       trimLeft (line);

      Evaluator ev;
      ev.module = module;
      ev.out = decl;
      ev.vars = vars;
      ev.cls = eval_cls;

      ev.emitLine (content);
   }
}

static void addClassTemplate (Class * cls, TemplateBody * body,
                              Dictionary <string, string> & vars, Module * module, int group)
// class-level function template (members, decl, impl, dtor)
{
   TemplateLines * lines = body->findSection ("members");
   if (lines != NULL)
   {
      for (size_t i = 0; i < lines->size (); i++)
      {
         string line = substText ((* lines) [i], vars);
         if (trim (line) != "")
            addMemberVar (cls, trim (line), group, false);
      }
   }

   lines = body->findSection ("decl");
   if (lines != NULL && ! lines->empty ())
      addDeclSection (cls, lines, vars, module, cls, group);

   if (body->hasCode ("impl"))
   {
      SimpleDecl * code = new SimpleDecl;
      code->Kind = impl;
      code->Group = group;
      cls->add (code);
      evalInto (code, body, "impl", vars, module, cls, NULL, no_prefix);
      code->emptyLine (); // blank line after the generated functions
   }

   if (body->hasCode ("dtor"))
   {
      Func * func = cls->getCleanup ();
      evalInto (func, body, "dtor", vars, module, cls, NULL, no_prefix);
   }
}

/* ---------------------------------------------------------------------- */

void templateConvFunctions (Module * module)
// conversion functions for all enums, generated from the conv template
{
   TemplateBody * body = module->templates->findFunc ("conv");
   if (body == NULL)
      return;

   Element * item = module->getFirstElem ();
   while (item != NULL)
   {
      EnumType * type = item->toEnumType ();

      if (type != NULL && type->Name != "")
      {
         Dictionary <string, string> vars = module->templates->subst;
         vars ["Type"] = type->Name;

         addFuncTemplate (module, body, vars, norm_group, NULL, type);
      }

      item = item->getNextElem ();
   }
}

void templateClassIO (Module * module, Class * cls)
// read, write and call functions of one class
{
   TemplateSet * templates = module->templates;

   Dictionary <string, string> vars = templates->subst;
   vars ["Class"] = cls->Name;

   TemplateBody * body;

   body = templates->findFunc ("read");
   if (body != NULL)
      addFuncTemplate (module, body, vars, norm_group, cls, NULL);

   body = templates->findFunc ("write");
   if (body != NULL)
      addFuncTemplate (module, body, vars, norm_group, cls, NULL);

   body = templates->findFunc ("call");
   if (body != NULL)
      addFuncTemplate (module, body, vars, norm_group, cls, NULL);
}

static void addClassFuncTemplate (Class * cls, TemplateBody * body,
                                  Dictionary <string, string> & vars, Module * module,
                                  int group, const TemplateLines & impl_prefix)
// class-level method template (decl and impl sections);
// the impl_prefix lines are put at the beginning of the method body
{
   TemplateLines * lines = body->findSection ("decl");
   if (lines != NULL && ! lines->empty ())
   {
      SimpleDecl * decl = new SimpleDecl;
      decl->Kind = intf;
      decl->Group = group;
      decl->access = PublicAccess;
      cls->add (decl);
      evalInto (decl, body, "decl", vars, module, cls, NULL, no_prefix);
   }

   lines = body->findSection ("impl");
   if (lines != NULL && ! lines->empty ())
   {
      SimpleDecl * code = new SimpleDecl;
      code->Kind = impl;
      code->Group = group;
      cls->add (code);
      code->emptyLine (); // blank line before the generated methods
      evalInto (code, body, "impl", vars, module, cls, NULL, impl_prefix);
      code->emptyLine (); // blank line after the generated methods
   }
}

void templateProperties (Module * module, Class * cls)
// the properties method of one class, generated from the properties template
{
   TemplateBody * body = module->templates->findFunc ("properties");
   if (body == NULL)
      return;

   Dictionary <string, string> vars = module->templates->subst;
   vars ["Class"] = cls->Name;

   TemplateLines prefix;
   if (cls->Parent != "")
      prefix.add (cls->Parent + "::properties (prop);");

   addClassFuncTemplate (cls, body, vars, module, browse_group, prefix);
}

void templateSubitems (Module * module, Class * cls)
// the subitems method of one class, generated from the subitems template
{
   TemplateBody * body = module->templates->findFunc ("subitems");
   if (body == NULL)
      return;

   Dictionary <string, string> vars = module->templates->subst;
   vars ["Class"] = cls->Name;

   TemplateLines prefix;
   if (cls->Parent != "")
      prefix.add (cls->Parent + "::subitems (tree);");

   addClassFuncTemplate (cls, body, vars, module, browse_group, prefix);
}

void listTemplates (List * list)
// list_item and list_owner templates of one list
{
   Class * element_cls = list->elementCls ();
   Class * source_cls = list->sourceCls ();

   if (element_cls == NULL || source_cls == NULL)
      return;

   Module * module = currentModuleOrNull (source_cls);
   if (module == NULL || module->templates == NULL)
      return;

   TemplateSet * templates = module->templates;

   TemplateBody * item_body = templates->findFunc ("list_item");
   TemplateBody * owner_body = templates->findFunc ("list_owner");

   if (item_body == NULL && owner_body == NULL)
      return;

   // variables shared by both templates
   Dictionary <string, string> list_vars = templates->subst;
   list_vars ["Elem"] = list->element; // the element class of the list
   if (list->Suffix1 != "") list_vars ["Item"] = list->Suffix1;
   if (list->Suffix2 != "") list_vars ["Items"] = list->Suffix2;
   if (list->Up != "")
   {
      list_vars ["Up"] = list->Up;
      list_vars ["Owner"] = firstUpperCase (list->Up);
   }

   if (item_body != NULL)
   {
      Dictionary <string, string> vars = list_vars;
      vars ["Class"] = list->element;   // the item class
      vars ["List"] = source_cls->Name;

      addClassTemplate (element_cls, item_body, vars, module, list->Group);
   }

   if (owner_body != NULL)
   {
      Dictionary <string, string> vars = list_vars;
      vars ["Class"] = source_cls->Name; // the owner class
      vars ["List"] = source_cls->Name;

      addClassTemplate (source_cls, owner_body, vars, module, list->Group);
   }
}

CLOSE_NAMESPACE
