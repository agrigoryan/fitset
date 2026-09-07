#include <jni.h>

extern int fitset_fixture(void);
extern int fitset_checkerboard(void);

JNIEXPORT jint JNICALL Java_com_fitset_smoke_SmokeActivity_runSmoke(JNIEnv *env, jclass clazz) {
    (void)env;
    (void)clazz;

    int status = fitset_fixture();
    return status ? status : fitset_checkerboard();
}
