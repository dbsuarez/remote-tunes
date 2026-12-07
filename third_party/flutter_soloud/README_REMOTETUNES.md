# flutter_soloud 3.5.4, with one change

A copy of the package from pub.dev (Apache 2.0, see LICENSE; SoLoud is zlib/libpng), without its iOS and desktop folders.

The one change: `src/soloud/src/filter/soloud_eqfilter.cpp` and `src/soloud/include/soloud_eqfilter.h`. SoLoud's equalizer
could hardly change the bass and removed the highest notes while it ran, so it is eight peaking filters here.

To go to a newer version: copy it over this folder, put those two files back, and check the equalizer by ear.
