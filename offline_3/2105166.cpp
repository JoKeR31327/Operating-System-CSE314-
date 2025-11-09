#include<iostream>
#include<fstream>
#include<vector>
#include<random>

#include<chrono>
#include<map>
#include<atomic>
#include<pthread.h>
#include<semaphore.h>

#include<unistd.h>
using namespace std;


ofstream output;

int N,M,x,y;
int groups;

auto start=chrono::high_resolution_clock::now();
long long get_time(){
    auto now=chrono::high_resolution_clock::now();
    return chrono::duration_cast<chrono::seconds>(now-start).count();
}

int poission_value(double lambda=7){
    random_device rd;
    mt19937 gen(rd());
    poisson_distribution<int> pd(lambda);
    return pd(gen);
}

atomic<int> completed_groups(0);
vector<int> group_done;
vector<int> leaders;
vector<vector<int>> all_groups;


pthread_mutex_t log_mutex;
void log(const string& msg){
    pthread_mutex_lock(&log_mutex);
    output<<msg<<endl;
    pthread_mutex_unlock(&log_mutex);
}


pthread_mutex_t done_mutex=PTHREAD_MUTEX_INITIALIZER;
pthread_cond_t done_cond=PTHREAD_COND_INITIALIZER;
pthread_mutex_t reader_count_mutex;
int readers=0;
sem_t try_read,giv_acc;
bool done=false;
map<int,pthread_mutex_t> group_mutexes;
sem_t stations[4];

void* readings(void* arg){
    int id=*((int*)arg);
    while(true){
        // cout<<"readers "<<readers<<endl;
        int t = poission_value();
        if(t<1)t=1;
        sleep(t);
        bool final_log=false;
        pthread_mutex_lock(&done_mutex);
        if(done){
            pthread_mutex_unlock(&done_mutex);
            if(!final_log){
                log("Intelligence Staff "+to_string(id)+" began reviewing logbook at time "+to_string(get_time())+". Operations completed = "+to_string(completed_groups.load()));
                final_log= true;
            }
            break;
        }
        pthread_mutex_unlock(&done_mutex);

        sem_wait(&try_read);
        pthread_mutex_lock(&reader_count_mutex);
        readers++;

        if(readers==1) sem_wait(&giv_acc);
        pthread_mutex_unlock(&reader_count_mutex);
        sem_post(&try_read);


        log("Intelligence Staff "+to_string(id)+" began reviewing logbook at time "+to_string(get_time())+". Operations completed = "+to_string(completed_groups.load()));
        sleep(1);

        pthread_mutex_lock(&reader_count_mutex);
        readers--;
        if(readers==0) sem_post(&giv_acc);
        pthread_mutex_unlock(&reader_count_mutex);

    }

    return nullptr;
}
void* writings(void* arg){
    int id=*((int*)arg);
    delete (int*)arg;
    int station=id%4;

    sleep(poission_value());
    log("Operative "+to_string(id)+" has arrived at typewriting station at time "+to_string(get_time()));
    sem_wait(&stations[station]);


    sleep(x);
    
    log("Operative "+to_string(id)+" has completed document recreation at time "+to_string(get_time()));
    sem_post(&stations[station]);

    int group_num=(id-1)/M;

    pthread_mutex_lock(&group_mutexes[group_num]);
    group_done[group_num]++;
    bool is_leader=(id==leaders[group_num]);
    pthread_mutex_unlock(&group_mutexes[group_num]);


    if(is_leader){
        while(true){
            pthread_mutex_lock(&group_mutexes[group_num]);
            bool ready=(group_done[group_num]==M);
            pthread_mutex_unlock(&group_mutexes[group_num]);
            if(ready) break;
            sleep(1);
        }

        log("Unit "+to_string(group_num+1)+" has completed document recreation phase at time "+to_string(get_time()));
        sem_wait(&giv_acc);

        log("Unit "+to_string(group_num+1)+" leader Operative "+to_string(id)+" began writing to logbook at time "+to_string(get_time()));
        sleep(y);
        completed_groups++;
        log("Unit "+to_string(group_num+1)+" has completed intelligence distribution at time "+to_string(get_time()));

        sem_post(&giv_acc);
        pthread_mutex_lock(&done_mutex);

        if(completed_groups==groups){
            done=true;
            pthread_mutex_unlock(&done_mutex);
            pthread_cond_broadcast(&done_cond);
        }else{
            pthread_mutex_unlock(&done_mutex);
        }
    }
    return nullptr;
}

void start_thread(){

    start=chrono::high_resolution_clock::now();
    pthread_t readers_thread[2];
    int reader_ids[2]={1,2};
    for(int i=0;i<2;i++){
        pthread_create(&readers_thread[i],nullptr,readings,&reader_ids[i]);
    }

    vector<pthread_t> threads(N+1);
    for(int i=1;i<=N;i++){
        int* id=new int(i);
        pthread_create(&threads[i],nullptr,writings,id);
    }

    for(int i=1;i<=N;i++){
        pthread_join(threads[i],nullptr);
    }

    for(int i=0;i<2;i++){
        pthread_join(readers_thread[i],nullptr);
    }

}

void init(){
    pthread_mutex_init(&log_mutex,nullptr);
    pthread_mutex_init(&reader_count_mutex,nullptr);
    sem_init(&try_read,0,1);
    sem_init(&giv_acc,0,1);

    for(int i=0;i<4;i++) sem_init(&stations[i],0,1);
    group_done.resize(groups,0);

    for(int i=0;i<groups;i++){
        pthread_mutex_t mutex;
        pthread_mutex_init(&mutex,nullptr);
        group_mutexes[i]=mutex;
        vector<int> group;

        for(int j=0;j<M;j++){
            group.push_back(i*M+j+1);
        }
        leaders.push_back(group.back());
        all_groups.push_back(group);
    }

    start_thread();

}

int main(int argc,char* argv[]){
    if(argc!=3){
        cout<<"Error"<<endl;
        return 1;
    }
    
    ifstream input(argv[1]);
    output.open(argv[2]);
    input>>N>>M>>x>>y;
    groups=N/M;
    init();
    output.close();
    return 0;
}
