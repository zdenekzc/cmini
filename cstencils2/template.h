/* template.h - template-driven code generation (stencil files)
   a stencil file (see examples/stencil.t) contains subst, type and func
   statements; the templates are evaluated instead of the hardcoded stencils
   (text IO, enum conversions and the linked list machinery) */

#ifndef __PROG_TEMPLATE_H__
#define __PROG_TEMPLATE_H__

#include "code.h"
#include "sequence.h"     /* Sequence <T> - built into cmini, for g++ utils/containers.h */
#include "dictionary.h"   /* Dictionary <K, V> - the same */

OPEN_NAMESPACE

/* ---------------------------------------------------------------------- */

/* cmini: the built-in containers hold 8-byte values only (numbers, pointers,
   std::string) - nested containers and objects are kept by pointer */

typedef Sequence <string> TemplateLines;

class TemplateSection
// lines of one named section
{
   public:
      TemplateLines lines;
};

class TemplateBody
// named sections of template text (e.g. read, write, get, set
// for type templates; decl, impl, members, dtor for func templates)
{
   public:
      Dictionary <string, TemplateSection *> sections;

   public:
      TemplateLines * findSection (string name);
      bool hasCode (string name); // section exists and is not empty
};

class TemplateSet
// all templates of a module (subst variables, type templates, func templates)
{
   public:
      Dictionary <string, string> subst;                  // default substitution variables

      Dictionary <string, TemplateBody *> type_templates; // int, string, bool, enum, pointer, list
      Dictionary <string, TemplateBody *> func_templates; // read, write, call, conv, list_item, ...

      Dictionary <string, string> func_kind;              // func template kind (class, list, enum)

   public:
      void setSubst (string name, string value);
      string getSubst (string name, string default_value);

      TemplateBody * findType (string name);
      TemplateBody * findFunc (string name);

      TemplateBody * typeBody (string name); // find or create
      TemplateBody * funcBody (string name);
};

/* ---------------------------------------------------------------------- */

/* parsing (called from Module::readSubitem) */

void readSubstStatement (EnvInput & io, Module * module);
void readTypeStatement (EnvInput & io, Module * module);
void readFuncStatement (EnvInput & io, Module * module);
void readStencilStatement (EnvInput & io, Module * module);

/* ---------------------------------------------------------------------- */

/* evaluation */

void templateConvFunctions (Module * module);
// conversion functions for enums (instead of addConvFunctions)

void templateClassIO (Module * module, Class * cls);
// read, write and call functions of one class (instead of
// readText, writeText and callMethods)

void templateProperties (Module * module, Class * cls);
// the properties method of one class (instead of classProperties)

void templateSubitems (Module * module, Class * cls);
// the subitems method of one class (instead of classSubitems)

void listTemplates (List * list);
// list_item and list_owner templates of one list (instead of
// linkMethod, getFunc, insertMethods and removeMethods)

CLOSE_NAMESPACE

#endif /* __PROG_TEMPLATE_H__ */
