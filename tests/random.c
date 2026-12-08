#include <stdio.h>
#include <stdlib.h>

int main() {
    srand(2);
    for (size_t i = 0; i < 10; ++i)
    {
        // printf("%lf\n",    (double)(rand()%0x7fffffff) / (double)0x7fffffff);
        printf("%d\n", rand());
    }
    return 0;
}