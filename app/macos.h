#pragma once
#include <stdint.h>

// All callbacks run on the GTK thread. No AppKit objects cross this boundary.
void leaf_mac_environment(void);
void leaf_mac_start(void);
void leaf_mac_size(int *width, int *height);
void leaf_mac_appearance(int dark);
int leaf_mac_key(void *event);
int leaf_mac_confirm_clear(void);

void leaf_emit(uint32_t id);
int leaf_open_file(const char *path);
int leaf_edit(char key, int execute);
