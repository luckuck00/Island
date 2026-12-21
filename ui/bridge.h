#include <stdint.h>
#include <stdbool.h>
double measure(uint64_t *bytes);
char *music_script(int app,int window,int tab,int action,uint32_t expected);
void release_script(char *s);
int installShortcut(void (*callback)(int));
void removeShortcut(void);
int checkShortcut(int);
char *read_pods(void);
char *remember_text(const uint8_t *text,uintptr_t len);
void clear_history(void);
char *player_command(int app,int win,int tab,int action,uint32_t identity);
char *pet_list(const char *path);
bool pet_valid(const char *json);
int pet_mode(bool enabled,bool only_open,bool open,bool reduced);
char *petdex_entry(const char *input,const uint8_t *data,uintptr_t len);
char *monitor_details(bool reset);

int configureShortcuts(const uint32_t *input, uintptr_t count, bool partial);
