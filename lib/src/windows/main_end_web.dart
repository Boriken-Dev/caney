/// A page is not told in time: see `main_end_io.dart`.
void Function()? watchMainEnd(void Function() ending) => null;

bool guardMainEnd() => false;
