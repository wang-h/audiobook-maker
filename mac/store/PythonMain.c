/* Launch the bundled CPython library from the app's inheriting sandbox. */
extern int Py_BytesMain(int argc, char **argv);

int main(int argc, char **argv) {
    return Py_BytesMain(argc, argv);
}
