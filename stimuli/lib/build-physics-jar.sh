#!/bin/sh
# Rebuild stimuli/lib/opticka-physics.jar from src/opticka/PhysicsSync.java.
#
# The jar is committed, so this only needs running after editing the Java
# source. Requires a JDK on the path (javac + jar). --release 8 keeps the
# bytecode loadable by every MATLAB JVM from R2018a onwards.
set -e
cd "$(dirname "$0")"
out=$(mktemp -d)
javac --release 8 -nowarn -cp dyn4j-6.0.0.jar -d "$out" src/opticka/PhysicsSync.java
jar cf opticka-physics.jar -C "$out" .
rm -r "$out"
echo "wrote $(pwd)/opticka-physics.jar"
