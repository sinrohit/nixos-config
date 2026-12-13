{
  writeShellApplication,
  wakeonlan,
  netcat,
  gawk,
  gnugrep,
}:
writeShellApplication {
  name = "wake-atlas";
  runtimeInputs = [
    wakeonlan
    netcat
    gawk
    gnugrep
  ];
  text = builtins.readFile ./wake-atlas;
}
