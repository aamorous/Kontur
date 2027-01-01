#ifndef KENGINE_DOCUMENTS_ANDROID_H
#define KENGINE_DOCUMENTS_ANDROID_H

unsigned char *ke_documents_request(const unsigned char *request, int length, int *out_length);
void ke_documents_free(unsigned char *data);

#endif
