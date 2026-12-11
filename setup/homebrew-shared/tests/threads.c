#include <pthread.h>

static pthread_mutex_t mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t changed = PTHREAD_COND_INITIALIZER;
static int ready;
static int released;
__thread int tls_value;

static void checkpoint(void)
{
}

static void *worker(void *arg)
{
  tls_value = *(int *)arg;
  pthread_mutex_lock(&mutex);
  ++ready;
  pthread_cond_broadcast(&changed);
  while (!released)
    pthread_cond_wait(&changed, &mutex);
  pthread_mutex_unlock(&mutex);
  return 0;
}

int main(void)
{
  pthread_t first, second;
  int first_value = 11;
  int second_value = 22;
  tls_value = 33;

  if (pthread_create(&first, 0, worker, &first_value) ||
      pthread_create(&second, 0, worker, &second_value))
    return 1;

  pthread_mutex_lock(&mutex);
  while (ready != 2)
    pthread_cond_wait(&changed, &mutex);
  checkpoint();
  released = 1;
  pthread_cond_broadcast(&changed);
  pthread_mutex_unlock(&mutex);

  pthread_join(first, 0);
  pthread_join(second, 0);
  return 0;
}
