/* stencil.t — vzorové funkce generátoru
   (spojové seznamy, textové čtení/zápis, volání metod; JSON a XML zatím ne) */

/* pravidla zápisu šablon:
   - $Jmeno nebo ${Jmeno} — substituční proměnná; provede se všude:
     v identifikátorech i uvnitř ' ' i " ".
     Forma ${Jmeno} k odlišení, kdy za jménem hned následuje další
     znak identifikátoru (např. read${Class}s); jinak stačí $Jmeno.
   - cokoli bez $ zůstane doslova (item, prev, first, param_value, ...)
   - @Jmeno — řídící konstrukce šablon:
        @attr { ... }     cyklus přes datové členy třídy
        @list { ... }     cyklus přes seznamy třídy
        @listof { ... }   cyklus přes seznamy, jejichž prvkem je třída
        @value { ... }    cyklus přes hodnoty enumu
        @call read     @call write
        @call get      @call set
        @call call     @call call_item
        @call prop     @call browse
        @call browse_ptr  @call subitem
                          místo vkopírování vzoru daného typu členu
                          (z odpovídající sekce type ... { ... })
   - "else" jako poslední řádek těla cyklu se nepíše — spojí se
     s první řádkou další větve ("else if ...") */

module stencil
{

/* ==================== SUBST ==================== */
/* výchozí hodnoty; přepíše je list.t:
   Suffix1 → Item, Suffix2 → Items, Up → Up (a k tomu Owner) */

subst
{
   Class = TItem;        // třída položky
   List  = TItemList;    // třída, která seznam vlastní
   Item  = Item;         // Suffix1 — členy a metody položky
   Items = Items;        // Suffix2 — metody seznamu
   Up    = owner;        // Up v list.t — jméno ukazatele na vlastníka
   Owner = Owner;        // totéž s verzálkou — pro názvy metod (getOwner)

   data  = data;         // parametr s ukazatelem na objekt
   io    = io;           // parametr Lexer * / Output *
}

/* při přepsání Up (např. Up = parent;) je potřeba přepsat i Owner:
   Owner = Parent; */

/* proměnné nastavované při vykonávání šablon:
   @attr  → $Attr (jméno členu), $AttrUp (totéž s verzálkou — pro jména
            metod get/set), $Type (typ členu), $Kind (druh typu pro @call)
   @list  → $Attr (jméno seznamu), $Type (typ prvku), $Item, $Items, $Up,
            $Owner (podle Suffix1, Suffix2, Up daného seznamu)
   @value → $Value (hodnota enumu), $Type (jméno enumu)
   šablona list_item: $Class = třída položky; list_owner: $Class = třída
   vlastníka a $Elem = třída položky */

/* ==================== TYPY ==================== */
/* vzory pro jeden datový člen; vkopírují se do funkčních šablon
   na místa značená @call <název sekce>:
   read, write, get, set  — textové čtení/zápis a volání metod
   prop, browse           — metody properties a subitems
   browse_ptr, subitem    — ukazatele a členové seznamů ve subitems
   call, call_item        — metody seznamu a metody položky seznamu */

type int
{
   prop  { prop->addInt ("$Attr", $Attr); }

   browse { tree->browseInt ("$Attr", $Attr); }

   read  { $data->set$AttrUp (io->readInt ()); }

   write
   {
      io->send ("$Attr");
      io->send ("=");
      io->writeInt ($data->get$AttrUp ());
      io->send (";");
   }

   get   { $data->get$AttrUp (); }

   set          // the whole "else if" branch of the call function
   {
      else if (io->isIdent ("set$AttrUp"))
      {
         io->nextToken ();
         io->checkSeparator ('(');

         int param_p_value = io->readInt ();

         io->checkSeparator (')');
         io->checkSeparator (';');

         $data->set$AttrUp (param_p_value);
      }
   }
}

type string
{
   prop  { prop->addStdString ("$Attr", $Attr); }

   browse { tree->browseStdString ("$Attr", $Attr); }

   read  { $data->set$AttrUp (io->readString ()); }

   write
   {
      io->send ("$Attr");
      io->send ("=");
      io->writeString ($data->get$AttrUp ());
      io->send (";");
   }

   get   { $data->get$AttrUp (); }

   set          // the whole "else if" branch of the call function
   {
      else if (io->isIdent ("set$AttrUp"))
      {
         io->nextToken ();
         io->checkSeparator ('(');

         string param_p_value = io->readString ();

         io->checkSeparator (')');
         io->checkSeparator (';');

         $data->set$AttrUp (param_p_value);
      }
   }
}

type bool
{
   prop  { prop->addBool ("$Attr", $Attr); }

   browse { tree->browseBool ("$Attr", $Attr); }

   read  { $data->set$AttrUp (io->readBool ()); }

   write
   {
      io->send ("$Attr");
      io->send ("=");
      io->writeBool ($data->get$AttrUp ());
      io->send (";");
   }

   get   { $data->get$AttrUp (); }

   set          // the whole "else if" branch of the call function
   {
      else if (io->isIdent ("set$AttrUp"))
      {
         io->nextToken ();
         io->checkSeparator ('(');

         bool param_p_value = io->readBool ();

         io->checkSeparator (')');
         io->checkSeparator (';');

         $data->set$AttrUp (param_p_value);
      }
   }
}

type enum
{
   prop  { prop->addStdString ("$Attr", conv_$Type ($Attr)); }

   read  { $data->set$AttrUp (conv_$Type (io->readIdent ())); }

   write
   {
      io->send ("$Attr");
      io->send ("=");
      io->writeIdent (conv_$Type ($data->get$AttrUp ()));
      io->send (";");
   }

   get   { $data->get$AttrUp (); }

   set          // enum values are not readable — no branch (as before)
   {
   }
}

type pointer    // ukazatel na třídu — načtení rekurzivně přes read třídy
{
   prop  { prop->addPointer ("$Attr", $Attr); }

   browse_ptr   // ukazatel jako podpoložka stromu (druhý průchod)
   {
      if ($Attr != NULL)
         tree->add ("$Attr", $Attr);
   }

   get   { $data->get$AttrUp (); }

   set          // the whole "else if" branch of the call function
   {
      else if (io->isIdent ("set$AttrUp"))
      {
         io->nextToken ();
         io->checkSeparator ('(');

         $Type param_p_value = io->read$Type ();

         io->checkSeparator (')');
         io->checkSeparator (';');

         $data->set$AttrUp (param_p_value);
      }
   }
}

type list       // v read/write se obsluhuje přes list_item / list_owner
{
   subitem      // členové seznamu jako podpoložky stromu
   {
      for ($Type * subitem = first$Item; subitem != NULL; subitem = subitem->next$Item)
         tree->add ("item", subitem);
   }

   get   { $data->get$AttrUp (); }

   call          // větve volání metod seznamu ve funkci call$Class
   {
      if (io->isIdent ("getFirst$Item"))
      {
         io->nextToken ();
         io->checkSeparator ('(');
         io->checkSeparator (')');
         io->checkSeparator (';');

         $data->getFirst$Item ();
      }
      else if (io->isIdent ("getLast$Item"))
      {
         io->nextToken ();
         io->checkSeparator ('(');
         io->checkSeparator (')');
         io->checkSeparator (';');

         $data->getLast$Item ();
      }
      else if (io->isIdent ("insertFirst$Item"))
      {
         io->nextToken ();
         io->checkSeparator ('(');

         $Type * param_item = io->read$Type ();

         io->checkSeparator (')');
         io->checkSeparator (';');

         $data->insertFirst$Item (param_item);
      }
      else if (io->isIdent ("insertLast$Item"))
      {
         io->nextToken ();
         io->checkSeparator ('(');

         $Type * param_item = io->read$Type ();

         io->checkSeparator (')');
         io->checkSeparator (';');

         $data->insertLast$Item (param_item);
      }
      else if (io->isIdent ("removeAll$Items"))
      {
         io->nextToken ();
         io->checkSeparator ('(');
         io->checkSeparator (')');
         io->checkSeparator (';');

         $data->removeAll$Items ();
      }
      else
   }

   call_item     // větve metod položky seznamu (třída položky)
   {
      if (io->isIdent ("getPrev$Item"))
      {
         io->nextToken ();
         io->checkSeparator ('(');
         io->checkSeparator (')');
         io->checkSeparator (';');

         $data->getPrev$Item ();
      }
      else if (io->isIdent ("getNext$Item"))
      {
         io->nextToken ();
         io->checkSeparator ('(');
         io->checkSeparator (')');
         io->checkSeparator (';');

         $data->getNext$Item ();
      }
      else if (io->isIdent ("get$Owner"))
      {
         io->nextToken ();
         io->checkSeparator ('(');
         io->checkSeparator (')');
         io->checkSeparator (';');

         $data->get$Owner ();
      }
      else if (io->isIdent ("insertPrev$Item"))
      {
         io->nextToken ();
         io->checkSeparator ('(');

         $Type * param_item = io->read$Type ();

         io->checkSeparator (')');
         io->checkSeparator (';');

         $data->insertPrev$Item (param_item);
      }
      else if (io->isIdent ("insertNext$Item"))
      {
         io->nextToken ();
         io->checkSeparator ('(');

         $Type * param_item = io->read$Type ();

         io->checkSeparator (')');
         io->checkSeparator (';');

         $data->insertNext$Item (param_item);
      }
      else if (io->isIdent ("remove$Item"))
      {
         io->nextToken ();
         io->checkSeparator ('(');
         io->checkSeparator (')');
         io->checkSeparator (';');

         $data->remove$Item ();
      }
      else
   }
}

/* ==================== FUNKČNÍ ŠABLONY ==================== */
/* sekce: decl (do .hpp), impl (do .cpp), members (datové členy do .hpp),
   ctor_init (inicializace v konstruktoru), dtor (tělo destruktoru) */

/* ---------- konverze enum <-> text ---------- */

func conv (enum enum_type)
{
   decl
   {
      string conv_$Type ($Type value);
   }

   impl
   {
      string conv_$Type ($Type value)
      {
         switch (value)
         {
            @value        // pro každou hodnotu enumu
            {
               case $Value :
                  return "$Value";
            }
            default :
               return "?";
         }
      }
   }
}

/* ---------- čtení jednoho objektu ---------- */

func read (class cls)
{
   decl
   {
      $Class * read$Class (Lexer * io);
   }

   impl
   {
      $Class * read$Class (Lexer * io)
      {
         $Class * data = new $Class;

         io->checkIdent ("$Class");
         io->checkSeparator ('{');

         while (! io->isSeparator ('}'))
         {
            @attr         // první průchod bez "else", ostatní s "else"
            {
               if (io->isIdent ("$Attr"))
               {
                  io->nextToken ();
                  io->checkSeparator ('=');
                  @call read      // tělo podle typu atributu
                  io->checkSeparator (';');
               }
               else
            }
            io->error ("Unknown field name");
         }

         io->checkSeparator ('}');

         if (io->isSeparator (';'))
            io->nextToken ();

         return data;
      }
   }
}

/* ---------- zápis jednoho objektu ---------- */

func write (class cls)
{
   decl
   {
      void write$Class (Output * io, $Class * data);
   }

   impl
   {
      void write$Class (Output * io, $Class * data)
      {
         io->send ("$Class");
         io->send ("{");

         @attr
         {
            @call write
         }

         io->send ("}");
         io->send (";");
      }
   }
}

/* ---------- volání metod v textovém formátu ---------- */

func call (class cls)
{
   decl
   {
      void call$Class (Lexer * io, $Class * data);
   }

   impl
   {
      void call$Class (Lexer * io, $Class * data)
      {
         @list      // metody seznamů (getFirstItem, insertLastItem, ...)
         {
            @call call
         }
         @attr      // get a set metody každého datového členu
         {
            if (io->isIdent ("get$AttrUp"))
            {
               io->nextToken ();
               io->checkSeparator ('(');
               io->checkSeparator (')');
               io->checkSeparator (';');

               @call get
            }
            @call set          // celá větev "else if" nebo nic (enum)
            else
         }
         @listof    // metody položky seznamu (getPrevItem, insertPrevItem, ...)
         {
            @call call_item
         }
         io->error ("Unknown field name");
      }
   }
}

/* ---------- popis datových členů (PropertyIfc) ---------- */
/* metoda třídy; volání metody rodičovské třídy se doplní automaticky */

func properties (class cls)
{
   decl
   {
      virtual void properties (PropertyIfc * prop);
   }

   impl
   {
      void $Class::properties (PropertyIfc * prop)
      {
         @attr
         {
            @call prop
         }
      }
   }
}

/* ---------- podpoložky stromu (TreeIfc) ---------- */
/* metoda třídy; volání metody rodičovské třídy se doplní automaticky;
   skalární členy, pak ukazatele a pak členové seznamů */

func subitems (class cls)
{
   decl
   {
      virtual void subitems (TreeIfc * tree);
   }

   impl
   {
      void $Class::subitems (TreeIfc * tree)
      {
         @attr
         {
            @call browse
         }
         @attr
         {
            @call browse_ptr
         }
         @list
         {
            @call subitem
         }
      }
   }
}

/* ---------- spojový seznam: strana položky ---------- */
/* provede se pro třídu položky, na kterou ukazuje nějaký list <...>;
   hodnoty Item / Up přepisuje Suffix1 / Up daného seznamu */

func list_item (list lst)
{
   members
   {
      $Class * prev$Item;
      $Class * next$Item;
      $List * $Up;
   }

   decl
   {
      $Class * getPrev$Item () { return prev$Item; }
      $Class * getNext$Item () { return next$Item; }
      $List * get$Owner () { return $Up; }
      void insertPrev$Item ($Class * item);
      void insertNext$Item ($Class * item);
      void remove$Item ();
   }

   ctor_init
   {
      prev$Item (NULL),
      next$Item (NULL),
      $Up (NULL)
   }

   dtor
   {
      if ($Up != NULL)
         remove$Item ();
   }

   impl
   {
      void $Class::insertPrev$Item ($Class * item)
      {
         assert (this != NULL);
         assert ($Up != NULL);
         $Up->link$Item (item, prev$Item, this);
      }

      void $Class::insertNext$Item ($Class * item)
      {
         assert (this != NULL);
         assert ($Up != NULL);
         $Up->link$Item (item, this, next$Item);
      }

      void $Class::remove$Item ()
      {
         assert (this != NULL);
         assert ($Up != NULL);

         if (prev$Item == NULL)
            $Up->first$Item = next$Item;
         else
            prev$Item->next$Item = next$Item;

         if (next$Item == NULL)
            $Up->last$Item = prev$Item;
         else
            next$Item->prev$Item = prev$Item;

         prev$Item = NULL;
         next$Item = NULL;
         $Up = NULL;
      }
   }
}

/* ---------- spojový seznam: strana vlastníka ---------- */
/* provede se pro třídu, která má člena list <...> */

func list_owner (list lst)
{
   members
   {
      $Elem * first$Item;
      $Elem * last$Item;
   }

   decl
   {
   protected:
      void link$Item ($Elem * item, $Elem * bef, $Elem * aft);
   public:
      $Elem * getFirst$Item () { return first$Item; }
      $Elem * getLast$Item () { return last$Item; }
      void insertFirst$Item ($Elem * item);
      void insertLast$Item ($Elem * item);
      void removeAll$Items ();
   }

   ctor_init
   {
      first$Item (NULL),
      last$Item (NULL)
   }

   dtor
   {
      removeAll$Items ();
   }

   impl
   {
      void $Class::link$Item ($Elem * item, $Elem * bef, $Elem * aft)
      {
         assert (this != NULL);
         assert (item != NULL);

         assert (item->prev$Item == NULL);
         assert (item->next$Item == NULL);
         assert (item->$Up == NULL);


         item->prev$Item = bef;
         item->next$Item = aft;
         item->$Up = this;

         if (bef == NULL)
            this->first$Item = item;
         else
            bef->next$Item = item;

         if (aft == NULL)
            this->last$Item = item;
         else
            aft->prev$Item = item;
      }

      void $Class::insertFirst$Item ($Elem * item)
      {
         assert (this != NULL);
         link$Item (item, NULL, first$Item);
      }

      void $Class::insertLast$Item ($Elem * item)
      {
         assert (this != NULL);
         link$Item (item, last$Item, NULL);
      }

      void $Class::removeAll$Items ()
      {
         $Elem * p = first$Item;
         while (p != NULL)
         {
            $Elem * t = p;
            p = p->next$Item;
            t->remove$Item ();
            delete t;
         }
         first$Item = NULL;
         last$Item = NULL;
      }
   }
}

/* JSON a XML — zatím vynecháno; přidá se později jako další
   funkční šablony func read_json / write_json / ... */

}
