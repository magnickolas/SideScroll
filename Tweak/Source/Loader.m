// Runs when dyld loads the dylib, before the host app's main().
extern void SideScrollTweakLoad(void);

__attribute__((constructor)) static void SideScrollTweakConstructor(void) {
  SideScrollTweakLoad();
}
