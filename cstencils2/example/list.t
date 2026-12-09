
module list
{
   stencil "stencil.t"; // generation driven by templates (without stencil: hardcoded stencils)

   header "<QString>"; // types of the browse interfaces (PropertyIfc)
   header "<QColor>";

   enum TKind
   {
      small,
      medium,
      large
   }

   class TItem
   {
      attr <string> name;
      attr <TKind> kind { Init = medium; };
      attr <int> value;
   }

   class TItemList
   {
      list <TItem> items
      {
         Comment = "list of items";
         Suffix1 = Item;
         Suffix2 = Items;
         Up = owner;
      }

      attr <string> name;
   }
}
