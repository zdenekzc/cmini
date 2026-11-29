// members declared later in the same class: method body, default member
// initializer and default parameter value
#include <stdio.h>

class Later
{
public:
    int f () { return g () + k; }    // g and k are declared later
    int h (int x = k) { return x; }  // default value: k is declared later
    int g () { return 3; }
    static const int k = 4;
};

class Init
{
public:
    int v = twice ();                // calls a method declared later
    int w = k;                       // uses a static member declared later
    int twice () { return 10; }
    static const int k = 5;
};

class EnumLater
{
public:
    int f () { return K + x; }       // K and x are declared later
    int h (int n = K) { return n; }  // default value: enum constant declared later
    int x;
    enum { K = 7 };
};

int main ()
{
    Later l;
    Init i;
    EnumLater e;
    e.x = 1;
    printf ("%d %d %d %d %d %d\n", l.f (), l.h (), i.v, i.w, e.f (), e.h ());
    return 0;
}
