#ifndef CLEANSPACE_CORE_H
#define CLEANSPACE_CORE_H

/*
 * C ABI for the CleanSpace Rust engine.
 * All functions returning `char *` allocate a heap string that MUST be
 * released with cs_free_string(). All strings are UTF-8 JSON.
 */

char *cs_disk_summary(void);
char *cs_categories(void);
char *cs_scan_category(const char *id);
char *cs_scan_all(void);
char *cs_delete(const char *request_json);
char *cs_delete_files(const char *request_json);
char *cs_filter_deletable(const char *request_json);
char *cs_find_duplicates(void);
char *cs_dir_breakdown(const char *path);
char *cs_entry_size_pruned(const char *path);
char *cs_list_dir(const char *path);
char *cs_entry_size(const char *path);
char *cs_has_full_disk_access(void);
char *cs_memory_info(void);
char *cs_network_usage(void);
char *cs_list_snapshots(void);
char *cs_uninstall_apps(const char *request_json);
void cs_free_string(char *ptr);

#endif /* CLEANSPACE_CORE_H */
