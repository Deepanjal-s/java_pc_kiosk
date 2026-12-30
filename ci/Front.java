package com.labcontrol.engine;
/** Prints which program the kiosk sees in front. */
class Front { public static void main(String[] a) { long id = WindowsForeground.processId(); System.out.println(ProcessHandle.of(id).flatMap(p -> p.info().command()).map(c -> c.substring(c.lastIndexOf('\\') + 1)).orElse("none " + id)); } }
